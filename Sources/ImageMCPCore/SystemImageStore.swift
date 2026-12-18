import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct SystemImageStore: ImageStore {

    private var fileManager: FileManager { .default }

    public init() {}

    public func canonicalise(_ path: String) throws -> CanonicalPath {
        let expanded = UserHome.expandingTilde(in: path)
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(
                name: "path",
                reason:
                    "'\(ToolStandard.echo(path))' is not absolute. Give a full path, or one starting with ~"
            )
        }

        let standardised = URL(fileURLWithPath: expanded).standardizedFileURL
        if fileManager.fileExists(atPath: standardised.path) {
            return CanonicalPath(path: standardised.resolvingSymlinksInPath().path)
        }

        var missing: [String] = []
        var ancestor = standardised
        while ancestor.path != "/" {
            missing.append(ancestor.lastPathComponent)
            ancestor = ancestor.deletingLastPathComponent()
            if fileManager.fileExists(atPath: ancestor.path) {
                let resolved = missing.reversed().reduce(ancestor.resolvingSymlinksInPath()) {
                    $0.appendingPathComponent($1)
                }
                return CanonicalPath(path: resolved.path)
            }
        }
        return CanonicalPath(path: standardised.path)
    }

    public func probe(_ path: String) -> FolderState {
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            switch errno {
            case ENOENT, ENOTDIR: return .missing
            case EACCES: return .modeRefused
            default: return .macOSRefused
            }
        }
        close(descriptor)
        return .reachable
    }

    static func errnoCode(of error: Error) -> Int32? {
        let bridged = error as NSError
        if bridged.domain == NSPOSIXErrorDomain { return Int32(bridged.code) }
        if let underlying = bridged.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSPOSIXErrorDomain {
            return Int32(underlying.code)
        }
        return nil
    }

    static func refusal(of error: Error, path: String, writing: Bool) -> ToolError? {
        switch errnoCode(of: error) {
        case EPERM?: return .macOSRefused(path: path, writing: writing)
        case EACCES?: return .filePermissionRefused(path: path, writing: writing)
        default:
            let bridged = error as NSError
            guard bridged.domain == NSCocoaErrorDomain,
                bridged.code == NSFileReadNoPermissionError || bridged.code == NSFileWriteNoPermissionError
            else { return nil }
            return .macOSRefused(path: path, writing: writing)
        }
    }

    public func typeIdentifiers() -> [ImageTypeIdentifier] {
        let readable = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
        let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
        return readable.union(writable).sorted().map {
            ImageTypeIdentifier(
                identifier: $0, isReadable: readable.contains($0), isWritable: writable.contains($0))
        }
    }

    func openSource(_ path: ScopedPath) throws -> CGImageSource {
        guard fileManager.fileExists(atPath: path.path) else {
            throw ToolError.notFound(path: path.path)
        }
        let url = URL(fileURLWithPath: path.path)
        guard
            let source = CGImageSourceCreateWithURL(
                url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else {
            do {
                try FileHandle(forReadingFrom: url).close()
            } catch where Self.refusal(of: error, path: path.path, writing: false) != nil {
                throw Self.refusal(of: error, path: path.path, writing: false)!
            } catch {
                throw ToolError.notAnImage(path: path.path)
            }
            throw ToolError.notAnImage(path: path.path)
        }
        guard CGImageSourceGetCount(source) > 0, CGImageSourceGetStatus(source) == .statusComplete
        else {
            throw ToolError.notAnImage(path: path.path)
        }
        return source
    }

    func resolveIndex(_ requested: Int?, in source: CGImageSource, argument: String = "index")
        throws -> Int
    {
        let count = CGImageSourceGetCount(source)
        guard let requested else { return Swift.min(CGImageSourceGetPrimaryImageIndex(source), count - 1) }
        guard requested >= 0, requested < count else {
            throw ToolError.imageIndexOutOfRange(
                argument: argument, index: requested, imageCount: count)
        }
        return requested
    }

    static func statusName(_ status: CGImageSourceStatus) -> String {
        switch status {
        case .statusComplete: return "complete"
        case .statusIncomplete: return "incomplete"
        case .statusReadingHeader: return "readingHeader"
        case .statusUnknownType: return "unknownType"
        case .statusInvalidData: return "invalidData"
        case .statusUnexpectedEOF: return "unexpectedEOF"
        @unknown default: return "unknown"
        }
    }

    public func properties(_ path: ScopedPath, index: Int?) throws -> ImageProperties {
        let source = try openSource(path)
        let resolved = try resolveIndex(index, in: source)
        let container = CGImageSourceCopyProperties(source, nil) as? [String: Any]
        let image = CGImageSourceCopyPropertiesAtIndex(source, resolved, nil) as? [String: Any]
        return ImageProperties(
            type: CGImageSourceGetType(source) as String?,
            imageCount: CGImageSourceGetCount(source),
            primaryIndex: CGImageSourceGetPrimaryImageIndex(source),
            index: resolved,
            sourceStatus: Self.statusName(CGImageSourceGetStatus(source)),
            imageStatus: Self.statusName(CGImageSourceGetStatusAtIndex(source, resolved)),
            container: CoreFoundationValue.value(from: container),
            image: CoreFoundationValue.value(from: image))
    }

    public func metadataTags(
        _ path: ScopedPath, index: Int?, rootPath: String?, recursive: Bool
    ) throws -> ImageTags {
        let metadata: CGImageMetadata?
        let source: String
        var imageCount: Int?
        var resolved: Int?
        if path.path.lowercased().hasSuffix(".xmp") {
            guard fileManager.fileExists(atPath: path.path) else {
                throw ToolError.notFound(path: path.path)
            }
            let attributes = try? fileManager.attributesOfItem(atPath: path.path)
            guard (attributes?[.size] as? Int ?? 0) <= ToolCatalog.sidecarByteLimit else {
                throw ToolError.badArgument(
                    name: "path",
                    reason: "the XMP file is larger than \(ToolCatalog.sidecarByteLimit) bytes")
            }
            guard let data = fileManager.contents(atPath: path.path),
                let parsed = CGImageMetadataCreateFromXMPData(data as CFData)
            else { throw ToolError.notAnImage(path: path.path) }
            metadata = parsed
            source = "XMP sidecar"
        } else {
            let imageSource = try openSource(path)
            resolved = try resolveIndex(index, in: imageSource)
            imageCount = CGImageSourceGetCount(imageSource)
            metadata = CGImageSourceCopyMetadataAtIndex(imageSource, resolved!, nil)
            source = "image"
        }
        guard let metadata else {
            return ImageTags(tags: [], source: source, imageCount: imageCount, index: resolved)
        }
        var tags: [ImageTag] = []
        CGImageMetadataEnumerateTagsUsingBlock(
            metadata, rootPath as CFString?,
            [kCGImageMetadataEnumerateRecursively: recursive] as CFDictionary
        ) { tagPath, tag in
            tags.append(Self.describe(tag, path: tagPath as String))
            return true
        }
        return ImageTags(tags: tags, source: source, imageCount: imageCount, index: resolved)
    }

    static func typeName(_ type: CGImageMetadataType) -> String {
        switch type {
        case .invalid: return "invalid"
        case .default: return "default"
        case .string: return "string"
        case .arrayUnordered: return "arrayUnordered"
        case .arrayOrdered: return "arrayOrdered"
        case .alternateArray: return "alternateArray"
        case .alternateText: return "alternateText"
        case .structure: return "structure"
        @unknown default: return "unknown"
        }
    }

    static func describe(_ tag: CGImageMetadataTag, path: String) -> ImageTag {
        let qualifiers = (CGImageMetadataTagCopyQualifiers(tag) as? [CGImageMetadataTag] ?? []).map {
            qualifier -> Value in
            .object([
                "name": .string((CGImageMetadataTagCopyName(qualifier) as String?) ?? ""),
                "value": CoreFoundationValue.value(fromTag: qualifier),
            ])
        }
        return ImageTag(
            path: path,
            namespace: CGImageMetadataTagCopyNamespace(tag) as String?,
            prefix: CGImageMetadataTagCopyPrefix(tag) as String?,
            name: CGImageMetadataTagCopyName(tag) as String?,
            type: typeName(CGImageMetadataTagGetType(tag)),
            value: CoreFoundationValue.value(fromTag: tag),
            qualifiers: qualifiers)
    }

    public func view(
        _ path: ScopedPath, index: Int?, maxPixelSize: Int, withTransform: Bool,
        decodeRequest: DecodeRequest?
    ) throws -> ViewedImage {
        let source = try openSource(path)
        let resolved = try resolveIndex(index, in: source)
        let sourceProperties =
            CGImageSourceCopyPropertiesAtIndex(source, resolved, nil) as? [CFString: Any]
        let sourceWidth = sourceProperties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let sourceHeight = sourceProperties?[kCGImagePropertyPixelHeight] as? Int ?? 0

        var size = maxPixelSize
        while true {
            var options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
                kCGImageSourceCreateThumbnailWithTransform: withTransform,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            if let decodeRequest {
                options[kCGImageSourceDecodeRequest] =
                    decodeRequest == .toHDR ? kCGImageSourceDecodeToHDR : kCGImageSourceDecodeToSDR
            }
            guard
                let image = CGImageSourceCreateThumbnailAtIndex(source, resolved, options as CFDictionary)
            else {
                throw ToolError.storeFailure("Image I/O could not decode image \(resolved)")
            }
            let usesAlpha: Bool
            switch image.alphaInfo {
            case .none, .noneSkipFirst, .noneSkipLast: usesAlpha = false
            default: usesAlpha = true
            }
            let type = usesAlpha ? UTType.png.identifier : UTType.jpeg.identifier
            let data = try Self.encode(
                image, type: type,
                options: usesAlpha ? [:] : [kCGImageDestinationLossyCompressionQuality: ToolCatalog.viewQuality])
            if data.count <= ToolCatalog.viewByteLimit || size <= ToolCatalog.viewSmallestPixelSize {
                return ViewedImage(
                    data: data, mimeType: usesAlpha ? "image/png" : "image/jpeg",
                    width: image.width, height: image.height, sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight, imageCount: CGImageSourceGetCount(source),
                    index: resolved)
            }
            size = Swift.max(ToolCatalog.viewSmallestPixelSize, size * 3 / 4)
        }
    }

    static func encode(_ image: CGImage, type: String, options: [CFString: Any]) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type as CFString, 1, nil)
        else {
            throw ToolError.typeNotWritable(type: type, writableCount: writableCount)
        }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.storeFailure("Image I/O could not encode as \(type)")
        }
        return output as Data
    }

    static var writableCount: Int {
        (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []).count
    }

    static var auxiliaryTypes: [CFString] { [
        kCGImageAuxiliaryDataTypeDepth, kCGImageAuxiliaryDataTypeDisparity,
        kCGImageAuxiliaryDataTypePortraitEffectsMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationSkinMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationHairMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationTeethMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationGlassesMatte,
        kCGImageAuxiliaryDataTypeSemanticSegmentationSkyMatte,
        kCGImageAuxiliaryDataTypeHDRGainMap, kCGImageAuxiliaryDataTypeISOGainMap,
    ] }

    public func auxiliaryData(_ path: ScopedPath, index: Int?) throws -> AuxiliaryListing {
        let source = try openSource(path)
        let resolved = try resolveIndex(index, in: source)
        var entries: [AuxiliaryEntry] = []
        for type in Self.auxiliaryTypes {
            guard
                let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, resolved, type)
                    as? [CFString: Any]
            else { continue }
            let data = info[kCGImageAuxiliaryDataInfoData] as? Data
            let space = info[kCGImageAuxiliaryDataInfoColorSpace]
            entries.append(
                AuxiliaryEntry(
                    type: type as String,
                    dataDescription: CoreFoundationValue.value(
                        from: info[kCGImageAuxiliaryDataInfoDataDescription]),
                    metadata: CoreFoundationValue.value(
                        from: info[kCGImageAuxiliaryDataInfoMetadata]),
                    colorSpace: space.map { CoreFoundationValue.value(from: $0).stringValue ?? "" },
                    byteCount: data?.count ?? 0))
        }
        return AuxiliaryListing(
            entries: entries, imageCount: CGImageSourceGetCount(source), index: resolved)
    }
}
