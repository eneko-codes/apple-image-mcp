import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension SystemImageStore {

    func requireNewOutput(_ output: WriteScopedPath, type: String?) throws {
        var isDirectory: ObjCBool = false
        guard !FileManager.default.fileExists(atPath: output.path, isDirectory: &isDirectory) else {
            throw ToolError.outputExists(path: output.path)
        }
        let folder = (output.path as NSString).deletingLastPathComponent
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            throw ToolError.badArgument(
                name: "output_path",
                reason: "the folder '\(ToolStandard.echo(folder))' does not exist")
        }
        guard let type else { return }
        let extensions = UTType(type)?.tags[.filenameExtension] ?? []
        let used = (output.path as NSString).pathExtension.lowercased()
        guard extensions.isEmpty || extensions.contains(used) else {
            throw ToolError.extensionMismatch(
                output: output.path, type: type, extensions: extensions)
        }
    }

    func requireWritable(_ type: String) throws {
        let writable = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        guard writable.contains(type) else {
            throw ToolError.typeNotWritable(type: type, writableCount: writable.count)
        }
    }

    func commit(_ data: Data, to output: WriteScopedPath) throws {
        let folder = (output.path as NSString).deletingLastPathComponent
        let temporary = URL(fileURLWithPath: folder)
            .appendingPathComponent(".\(UUID().uuidString).tmp")
        var placed = false
        defer { if !placed { try? FileManager.default.removeItem(at: temporary) } }
        do {
            try data.write(to: temporary, options: .withoutOverwriting)
        } catch {
            if let refusal = Self.refusal(of: error, path: folder, writing: true) { throw refusal }
            throw ToolError.storeFailure("could not write to \(ToolStandard.echo(folder))")
        }
        guard renamex_np(temporary.path, output.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST { throw ToolError.outputExists(path: output.path) }
            throw ToolError.storeFailure("could not place the file at \(ToolStandard.echo(output.path))")
        }
        placed = true
    }

    func receipt(
        data: Data, output: WriteScopedPath, details: [String: Value] = [:]
    ) throws -> ImageReceipt {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ToolError.storeFailure("the written file could not be read back")
        }
        let images = (0..<CGImageSourceGetCount(source)).map { index -> ImageFacts in
            let properties =
                CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            return ImageFacts(
                width: properties?[kCGImagePropertyPixelWidth] as? Int,
                height: properties?[kCGImagePropertyPixelHeight] as? Int,
                depth: properties?[kCGImagePropertyDepth] as? Int,
                orientation: properties?[kCGImagePropertyOrientation] as? Int,
                hasAlpha: properties?[kCGImagePropertyHasAlpha] as? Bool)
        }
        return ImageReceipt(
            path: output.path, type: CGImageSourceGetType(source) as String?, bytes: data.count,
            images: images, details: details)
    }

    func readBack(_ data: Data) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) > 0
        else { throw ToolError.storeFailure("the result could not be read back") }
        return source
    }

    func imageProperties(_ source: CGImageSource, index: Int) -> [String: Any] {
        CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any] ?? [:]
    }

    func sourceType(_ source: CGImageSource, path: ScopedPath) throws -> String {
        guard let type = CGImageSourceGetType(source) as String? else {
            throw ToolError.notAnImage(path: path.path)
        }
        return type
    }

    func color(fromHex hex: String) -> CGColor? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let number = UInt32(digits, radix: 16) else { return nil }
        return CGColor(
            srgbRed: CGFloat((number >> 16) & 0xFF) / 255, green: CGFloat((number >> 8) & 0xFF) / 255,
            blue: CGFloat(number & 0xFF) / 255, alpha: 1)
    }

    public func convert(_ path: ScopedPath, request: ConvertRequest, to output: WriteScopedPath)
        throws -> ImageReceipt
    {
        let source = try openSource(path)
        try requireWritable(request.type)
        try requireNewOutput(output, type: request.type)

        let count = CGImageSourceGetCount(source)
        let indexes: [Int]
        if let asked = request.indexes {
            for index in asked where index >= count {
                throw ToolError.imageIndexOutOfRange(
                    argument: "indexes", index: index, imageCount: count)
            }
            indexes = asked
        } else {
            indexes = Array(0..<count)
        }

        var options: [CFString: Any] = [:]
        if let quality = request.lossyCompressionQuality {
            options[kCGImageDestinationLossyCompressionQuality] = quality
        }
        if let limit = request.imageMaxPixelSize {
            for index in indexes {
                let properties = imageProperties(source, index: index)
                let longest = Swift.max(
                    properties[kCGImagePropertyPixelWidth as String] as? Int ?? 0,
                    properties[kCGImagePropertyPixelHeight as String] as? Int ?? 0)
                guard limit <= longest else {
                    throw ToolError.badArgument(
                        name: "ImageMaxPixelSize",
                        reason:
                            "\(limit) is above the longest side of image \(index) (\(longest) pixels); this tool only shrinks"
                    )
                }
            }
            options[kCGImageDestinationImageMaxPixelSize] = limit
        }
        if let hex = request.backgroundColor {
            guard let color = color(fromHex: hex) else {
                throw ToolError.badArgument(
                    name: "BackgroundColor", reason: "a \"#RRGGBB\" hex color was expected")
            }
            options[kCGImageDestinationBackgroundColor] = color
        }
        if let flag = request.embedThumbnail { options[kCGImageDestinationEmbedThumbnail] = flag }
        if let flag = request.optimizeColorForSharing {
            options[kCGImageDestinationOptimizeColorForSharing] = flag
        }
        if let flag = request.preserveGainMap { options[kCGImageDestinationPreserveGainMap] = flag }
        if let encode = request.encodeRequest {
            switch encode {
            case .toSDR: options[kCGImageDestinationEncodeRequest] = kCGImageDestinationEncodeToSDR
            case .toISOHDR:
                options[kCGImageDestinationEncodeRequest] = kCGImageDestinationEncodeToISOHDR
            case .toISOGainmap:
                options[kCGImageDestinationEncodeRequest] = kCGImageDestinationEncodeToISOGainmap
            }
        }
        var png: [CFString: Any] = [:]
        if let value = request.pngInterlaceType { png[kCGImagePropertyPNGInterlaceType] = value }
        if let value = request.pngCompressionFilter {
            png[kCGImagePropertyPNGCompressionFilter] = value
        }
        if !png.isEmpty { options[kCGImagePropertyPNGDictionary] = png }
        if let value = request.tgaCompression {
            options[kCGImagePropertyTGADictionary] = [kCGImagePropertyTGACompression: value]
        }
        if let value = request.tiffCompression {
            options[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFCompression: value]
        }
        if let value = request.jfifIsProgressive {
            options[kCGImagePropertyJFIFDictionary] = [kCGImagePropertyJFIFIsProgressive: value]
        }

        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, request.type as CFString, indexes.count, nil)
        else { throw ToolError.typeNotWritable(type: request.type, writableCount: Self.writableCount) }
        for index in indexes {
            CGImageDestinationAddImageFromSource(destination, source, index, options as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.storeFailure(
                "Image I/O could not encode \(indexes.count) image(s) as \(request.type)")
        }
        let written = try readBack(data as Data)
        guard CGImageSourceGetCount(written) == indexes.count else {
            throw ToolError.notApplied(items: [
                "the file holds \(CGImageSourceGetCount(written)) of the \(indexes.count) images asked for; pass indexes with one index for a type that holds one image"
            ])
        }
        try commit(data as Data, to: output)
        return try receipt(data: data as Data, output: output)
    }

    public func createThumbnail(
        _ path: ScopedPath, request: ThumbnailRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt {
        let source = try openSource(path)
        let index = try resolveIndex(request.index, in: source)
        try requireWritable(request.type)
        try requireNewOutput(output, type: request.type)

        var options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: request.maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: request.withTransform,
        ]
        if request.fromImageAlways { options[kCGImageSourceCreateThumbnailFromImageAlways] = true }
        if request.fromImageIfAbsent {
            options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = true
        }
        if let factor = request.subsampleFactor { options[kCGImageSourceSubsampleFactor] = factor }
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
        else {
            throw ToolError.storeFailure(
                "Image I/O made no thumbnail for image \(index); pass CreateThumbnailFromImageAlways or CreateThumbnailFromImageIfAbsent")
        }
        let data = try Self.encode(thumbnail, type: request.type, options: [:])
        _ = try readBack(data)
        try commit(data, to: output)
        return try receipt(data: data, output: output)
    }

    func copyImageSource(
        _ path: ScopedPath, options: [CFString: Any], output: WriteScopedPath
    ) throws -> (data: Data, type: String, original: CGImageSource) {
        let source = try openSource(path)
        let type = try sourceType(source, path: path)
        try requireNewOutput(output, type: type)
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, type as CFString, CGImageSourceGetCount(source), nil)
        else {
            throw ToolError.typeNotCopyable(type: type, detail: "it has no writer on this Mac.")
        }
        var failure: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, &failure)
        else {
            let detail = failure.map { error -> String in
                let nsError = error.takeRetainedValue() as Error as NSError
                return "\(nsError.domain) \(nsError.code)."
            }
            throw ToolError.typeNotCopyable(type: type, detail: detail ?? "it refused the copy.")
        }
        return (data as Data, type, source)
    }

    public func setMetadata(
        _ path: ScopedPath, changes: [MetadataChange], namespaces: [MetadataNamespace],
        to output: WriteScopedPath
    ) throws -> ImageReceipt {
        let metadata = CGImageMetadataCreateMutable()
        for namespace in namespaces {
            var failure: Unmanaged<CFError>?
            guard
                CGImageMetadataRegisterNamespaceForPrefix(
                    metadata, namespace.uri as CFString, namespace.prefix as CFString, &failure)
            else {
                throw ToolError.badArgument(
                    name: "namespaces",
                    reason:
                        "'\(ToolStandard.echo(namespace.uri))' could not be registered with prefix '\(ToolStandard.echo(namespace.prefix))'"
                )
            }
        }
        for change in changes {
            switch change {
            case .tag(let tagPath, let value):
                let converted = CoreFoundationValue.object(from: value) as CFTypeRef
                guard
                    CGImageMetadataSetValueWithPath(
                        metadata, nil, tagPath as CFString, value.isNull ? kCFNull : converted)
                else {
                    throw ToolError.badArgument(
                        name: "tags",
                        reason:
                            "Image I/O refused the path '\(ToolStandard.echo(tagPath))': use prefix:name with a registered prefix, or pass namespaces first"
                    )
                }
            case .property(let dictionaryName, let propertyName, let value):
                let converted = CoreFoundationValue.object(from: value) as CFTypeRef
                guard
                    CGImageMetadataSetValueMatchingImageProperty(
                        metadata, dictionaryName as CFString, propertyName as CFString,
                        value.isNull ? kCFNull : converted)
                else {
                    throw ToolError.badArgument(
                        name: "tags",
                        reason:
                            "Image I/O has no tag for \(ToolStandard.echo(dictionaryName)) \(ToolStandard.echo(propertyName))"
                    )
                }
            }
        }
        let rewritten = try copyImageSource(
            path,
            options: [kCGImageDestinationMetadata: metadata, kCGImageDestinationMergeMetadata: true],
            output: output)
        let result = try readBack(rewritten.data)
        let resultMetadata = CGImageSourceCopyMetadataAtIndex(
            result, Swift.min(CGImageSourceGetPrimaryImageIndex(result), CGImageSourceGetCount(result) - 1), nil)
        let properties = imageProperties(
            result, index: Swift.min(CGImageSourceGetPrimaryImageIndex(result), CGImageSourceGetCount(result) - 1))
        var missing: [String] = []
        for change in changes {
            switch change {
            case .tag(let tagPath, let value):
                let tag = resultMetadata.flatMap {
                    CGImageMetadataCopyTagWithPath($0, nil, tagPath as CFString)
                }
                if value.isNull {
                    if tag != nil { missing.append("\(tagPath) is still present") }
                } else if let tag {
                    let found = CoreFoundationValue.value(fromTag: tag)
                    if !CoreFoundationValue.matches(requested: value, found: found) {
                        missing.append("\(tagPath) holds \(Self.compact(found)), not the requested value")
                    }
                } else {
                    missing.append("\(tagPath) is absent")
                }
            case .property(let dictionaryName, let propertyName, let value):
                let found = CoreFoundationValue.value(
                    from: (properties[dictionaryName] as? [String: Any])?[propertyName])
                if value.isNull {
                    if !found.isNull { missing.append("\(dictionaryName) \(propertyName) is still present") }
                } else if !CoreFoundationValue.matches(requested: value, found: found) {
                    missing.append(
                        "\(dictionaryName) \(propertyName) holds \(Self.compact(found)), not the requested value"
                    )
                }
            }
        }
        guard missing.isEmpty else { throw ToolError.notApplied(items: missing) }
        try commit(rewritten.data, to: output)
        return try receipt(
            data: rewritten.data, output: output, details: ["tagsVerified": .int(changes.count)])
    }

    static func compact(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let text = (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return ToolStandard.echo(text)
    }

    public func setOrientation(_ path: ScopedPath, orientation: Int, to output: WriteScopedPath)
        throws -> ImageReceipt
    {
        let rewritten = try copyImageSource(
            path, options: [kCGImageDestinationOrientation: orientation], output: output)
        let result = try readBack(rewritten.data)
        let found = imageProperties(result, index: 0)[kCGImagePropertyOrientation as String] as? Int
        guard found == orientation else {
            throw ToolError.notApplied(items: [
                "Orientation reads \(found.map(String.init) ?? "absent"), not \(orientation)"
            ])
        }
        try commit(rewritten.data, to: output)
        return try receipt(data: rewritten.data, output: output)
    }

    public func setDateTime(_ path: ScopedPath, dateTime: String, to output: WriteScopedPath) throws
        -> ImageReceipt
    {
        let rewritten = try copyImageSource(
            path, options: [kCGImageDestinationDateTime: dateTime], output: output)
        let result = try readBack(rewritten.data)
        let properties = imageProperties(result, index: 0)
        let fields: [(String, String, String)] = [
            (kCGImagePropertyExifDictionary as String, kCGImagePropertyExifDateTimeOriginal as String, "Exif DateTimeOriginal"),
            (kCGImagePropertyExifDictionary as String, kCGImagePropertyExifDateTimeDigitized as String, "Exif DateTimeDigitized"),
            (kCGImagePropertyTIFFDictionary as String, kCGImagePropertyTIFFDateTime as String, "TIFF DateTime"),
        ]
        let wanted = String(dateTime.filter(\.isNumber).prefix(14))
        var written: [String: Value] = [:]
        var matching = false
        for (dictionary, key, label) in fields {
            guard let text = (properties[dictionary] as? [String: Any])?[key] as? String else {
                continue
            }
            written[label] = .string(text)
            if String(text.filter(\.isNumber).prefix(14)) == wanted { matching = true }
        }
        guard matching else {
            throw ToolError.notApplied(items: [
                written.isEmpty
                    ? "the file holds no date field afterwards"
                    : "the date fields read \(Self.compact(.object(written))), not \(ToolStandard.echo(dateTime))"
            ])
        }
        try commit(rewritten.data, to: output)
        return try receipt(data: rewritten.data, output: output, details: ["dateFields": .object(written)])
    }

    static let xmpFreeNamespaces: Set<String> = [
        kCGImageMetadataNamespaceExif as String, kCGImageMetadataNamespaceExifAux as String,
        kCGImageMetadataNamespaceExifEX as String, kCGImageMetadataNamespaceTIFF as String,
        "http://ns.apple.com/ImageIO/1.0/",
    ]

    public func removeMetadata(
        _ path: ScopedPath, request: RemovalRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt {
        let source = try openSource(path)
        let type = try sourceType(source, path: path)
        try requireWritable(type)
        try requireNewOutput(output, type: type)

        var options: [CFString: Any] = [:]
        for name in request.dictionaries { options[name as CFString] = kCFNull }
        if request.excludeGPS { options[kCGImageMetadataShouldExcludeGPS] = true }
        if request.excludeXMP { options[kCGImageMetadataShouldExcludeXMP] = true }

        let count = CGImageSourceGetCount(source)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type as CFString, count, nil)
        else { throw ToolError.typeNotWritable(type: type, writableCount: Self.writableCount) }
        for index in 0..<count {
            CGImageDestinationAddImageFromSource(destination, source, index, options as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.storeFailure("Image I/O could not re-encode the image as \(type)")
        }

        let result = try readBack(data as Data)
        guard CGImageSourceGetCount(result) == count else {
            throw ToolError.notApplied(items: [
                "the file holds \(CGImageSourceGetCount(result)) of \(count) images"
            ])
        }
        let gpsDictionaryName = kCGImagePropertyGPSDictionary as String
        var remaining: [String] = []
        var remainingNames: [String: Value] = [:]
        for index in 0..<count {
            let properties = imageProperties(result, index: index)
            let reference = try pixelOnlyReference(source, index: index, type: type)
            let baseline = reference.properties
            let names = properties.keys.filter { $0.hasPrefix("{") }.sorted()
            remainingNames["image \(index)"] = .array(names.map { .string($0) })
            var dictionaries = request.dictionaries
            if request.excludeGPS { dictionaries.append(kCGImagePropertyGPSDictionary as String) }
            for name in dictionaries {
                guard let held = properties[name] as? [String: Any] else { continue }
                let structural = Set((baseline[name] as? [String: Any] ?? [:]).keys).union([
                    kCGImagePropertyOrientation as String
                ])
                let left = held.keys.filter { !structural.contains($0) }.sorted()
                if !left.isEmpty {
                    remaining.append(
                        "image \(index) still holds \(name): \(left.prefix(5).joined(separator: ", "))")
                }
            }
            let metadata = CGImageSourceCopyMetadataAtIndex(result, index, nil)
            let tags = metadata.map { CoreFoundationValue.tags(of: $0) } ?? []
            let baselineTags = reference.tagPaths
            if request.excludeGPS || request.dictionaries.contains(gpsDictionaryName) {
                for entry in tags where entry.path.hasPrefix("exif:GPS") {
                    remaining.append("image \(index) still holds the tag \(entry.path)")
                }
            }
            if request.excludeXMP {
                for entry in tags where !baselineTags.contains(entry.path) {
                    let namespace = CGImageMetadataTagCopyNamespace(entry.tag) as String? ?? ""
                    if !Self.xmpFreeNamespaces.contains(namespace) {
                        remaining.append("image \(index) still holds the XMP tag \(entry.path)")
                    }
                }
            }
        }
        guard remaining.isEmpty else { throw ToolError.remains(items: remaining) }
        try commit(data as Data, to: output)
        return try receipt(
            data: data as Data, output: output,
            details: ["remainingDictionaries": .object(remainingNames)])
    }

    func pixelOnlyReference(_ source: CGImageSource, index: Int, type: String) throws -> (
        properties: [String: Any], tagPaths: Set<String>
    ) {
        guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else {
            throw ToolError.storeFailure("Image I/O could not decode image \(index)")
        }
        let data = try Self.encode(image, type: type, options: [:])
        let reread = try readBack(data)
        let paths = CGImageSourceCopyMetadataAtIndex(reread, 0, nil)
            .map { CoreFoundationValue.tags(of: $0) } ?? []
        return (imageProperties(reread, index: 0), Set(paths.map(\.path)))
    }

    public func exportXMP(_ path: ScopedPath, index: Int?, to output: WriteScopedPath) throws
        -> ImageReceipt
    {
        let source = try openSource(path)
        let resolved = try resolveIndex(index, in: source)
        try requireNewOutput(output, type: "com.adobe.xmp")
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, resolved, nil),
            let data = CGImageMetadataCreateXMPData(metadata, nil) as Data?
        else {
            throw ToolError.badArgument(
                name: "path", reason: "image \(resolved) holds no metadata to export")
        }
        guard let reread = CGImageMetadataCreateFromXMPData(data as CFData) else {
            throw ToolError.storeFailure("the XMP packet could not be read back")
        }
        let expected = Set(CoreFoundationValue.tags(of: metadata).map(\.path).filter { !$0.hasPrefix("iio:") })
        let found = CoreFoundationValue.tags(of: reread)
        let missing = expected.subtracting(found.map(\.path))
        guard missing.isEmpty else {
            throw ToolError.notApplied(items: [
                "the packet lacks \(missing.count) of \(expected.count) tags, such as \(missing.sorted().prefix(3).joined(separator: ", "))"
            ])
        }
        try commit(data, to: output)
        return ImageReceipt(
            path: output.path, type: "com.adobe.xmp", bytes: data.count, images: [],
            details: ["tags": .int(found.count), "index": .int(resolved)])
    }

    public func createSequence(
        _ frames: [SequenceFrame], request: SequenceRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt {
        try requireWritable(request.type)
        try requireNewOutput(output, type: request.type)
        let sources = try frames.map { try openSource($0.path) }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, request.type as CFString, frames.count, nil)
        else { throw ToolError.typeNotWritable(type: request.type, writableCount: Self.writableCount) }

        let animation: (dictionary: CFString, loop: CFString, delay: CFString)? =
            switch request.type {
            case UTType.gif.identifier:
                (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFLoopCount, kCGImagePropertyGIFDelayTime)
            case UTType.png.identifier:
                (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGLoopCount, kCGImagePropertyAPNGDelayTime)
            case "public.heics":
                (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSLoopCount, kCGImagePropertyHEICSDelayTime)
            default: nil
            }
        if request.loopCount != nil || request.delayTimes != nil {
            guard animation != nil else {
                throw ToolError.badArgument(
                    name: request.loopCount != nil ? "LoopCount" : "DelayTime",
                    reason:
                        "timing applies to com.compuserve.gif, public.png (APNG) and public.heics only")
            }
        }
        if let animation, let loop = request.loopCount {
            CGImageDestinationSetProperties(
                destination, [animation.dictionary: [animation.loop: loop]] as CFDictionary)
        }
        for (position, source) in sources.enumerated() {
            var properties: [CFString: Any] = [:]
            if let animation, let delays = request.delayTimes {
                properties[animation.dictionary] = [animation.delay: delays[position]]
            }
            CGImageDestinationAddImageFromSource(
                destination, source, CGImageSourceGetPrimaryImageIndex(source), properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.storeFailure(
                "Image I/O could not write \(frames.count) frame(s) as \(request.type)")
        }
        let result = try readBack(data as Data)
        guard CGImageSourceGetCount(result) == frames.count else {
            throw ToolError.notApplied(items: [
                "the file holds \(CGImageSourceGetCount(result)) of \(frames.count) frames"
            ])
        }
        var details: [String: Value] = [:]
        if let container = CGImageSourceCopyProperties(result, nil) as? [String: Any] {
            for key in ["{GIF}", "{PNG}", "{HEICS}", "{FileContents}"] where container[key] != nil {
                if key == "{FileContents}" { continue }
                details[key] = CoreFoundationValue.value(from: container[key])
            }
        }
        try commit(data as Data, to: output)
        return try receipt(data: data as Data, output: output, details: details)
    }

    public func createSpatialPhoto(
        left: ScopedPath, right: ScopedPath, request: SpatialRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt {
        try requireNewOutput(output, type: UTType.heic.identifier)
        try requireWritable(UTType.heic.identifier)
        let leftSource = try openSource(left)
        let rightSource = try openSource(right)
        let leftIndex = CGImageSourceGetPrimaryImageIndex(leftSource)
        let rightIndex = CGImageSourceGetPrimaryImageIndex(rightSource)
        let leftSize = imageProperties(leftSource, index: leftIndex)
        let rightSize = imageProperties(rightSource, index: rightIndex)
        let leftDimensions = [
            leftSize[kCGImagePropertyPixelWidth as String] as? Int,
            leftSize[kCGImagePropertyPixelHeight as String] as? Int,
        ]
        let rightDimensions = [
            rightSize[kCGImagePropertyPixelWidth as String] as? Int,
            rightSize[kCGImagePropertyPixelHeight as String] as? Int,
        ]
        guard leftDimensions == rightDimensions, leftDimensions[0] != nil else {
            throw ToolError.badArgument(
                name: "right", reason: "the left and right images must have the same pixel size")
        }

        func properties(isLeft: Bool) -> [CFString: Any] {
            [
                kCGImagePropertyGroups: [
                    kCGImagePropertyGroupIndex: 0,
                    kCGImagePropertyGroupType: kCGImagePropertyGroupTypeStereoPair,
                    (isLeft ? kCGImagePropertyGroupImageIsLeftImage : kCGImagePropertyGroupImageIsRightImage): true,
                    kCGImagePropertyGroupImageDisparityAdjustment: request.disparityAdjustment,
                ] as [CFString: Any],
                kCGImagePropertyHEIFDictionary: [
                    kIIOMetadata_CameraExtrinsicsKey: [
                        kIIOCameraExtrinsics_Position: isLeft ? [0.0, 0.0, 0.0] : [request.baselineMeters, 0.0, 0.0],
                        kIIOCameraExtrinsics_Rotation: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
                    ],
                    kIIOMetadata_CameraModelKey: [
                        kIIOCameraModel_Intrinsics: request.intrinsics,
                        kIIOCameraModel_ModelType: request.cameraModelType == "GenericPinhole"
                            ? kIIOCameraModelType_GenericPinhole : kIIOCameraModelType_SimplifiedPinhole,
                    ],
                ] as [CFString: Any],
                kCGImagePropertyHasAlpha: false,
            ]
        }

        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.heic.identifier as CFString, 2,
                [kCGImagePropertyPrimaryImage: 0] as CFDictionary)
        else { throw ToolError.typeNotWritable(type: UTType.heic.identifier, writableCount: Self.writableCount) }
        CGImageDestinationAddImageFromSource(destination, leftSource, leftIndex, properties(isLeft: true) as CFDictionary)
        CGImageDestinationAddImageFromSource(destination, rightSource, rightIndex, properties(isLeft: false) as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.storeFailure("Image I/O could not write the spatial photo")
        }

        let result = try readBack(data as Data)
        guard CGImageSourceGetCount(result) == 2 else {
            throw ToolError.notApplied(items: [
                "the file holds \(CGImageSourceGetCount(result)) images, not 2"
            ])
        }
        var problems: [String] = []
        let container = CoreFoundationValue.value(
            from: (CGImageSourceCopyProperties(result, nil) as? [String: Any])?[
                kCGImagePropertyGroups as String])
        let group = container.arrayValue?.first?.objectValue
        if group?["GroupType"]?.stringValue != "StereoPair" {
            problems.append("the file holds no stereo pair group")
        }
        if group?["GroupImageIndexLeft"]?.intValue != 0
            || group?["GroupImageIndexRight"]?.intValue != 1
        {
            problems.append("the left and right images are not images 0 and 1 of the group")
        }
        if group?["GroupImageDisparityAdjustment"]?.intValue != request.disparityAdjustment {
            problems.append("the group does not hold the disparity adjustment")
        }
        for (index, x) in [(0, 0.0), (1, request.baselineMeters)] {
            let heif = CoreFoundationValue.value(
                from: imageProperties(result, index: index)[kCGImagePropertyHEIFDictionary as String])
            let model = heif.objectValue?["CameraModel"]?.objectValue
            let position = heif.objectValue?["CameraExtrinsics"]?.objectValue?["Position"]
            if !CoreFoundationValue.matches(
                requested: .array(request.intrinsics.map { .double($0) }),
                found: model?["Intrinsics"] ?? .null)
            {
                problems.append("image \(index) does not hold the camera intrinsics")
            }
            if !CoreFoundationValue.matches(
                requested: .array([.double(x), .double(0), .double(0)]), found: position ?? .null)
            {
                problems.append("image \(index) does not hold its camera position")
            }
        }
        guard problems.isEmpty else { throw ToolError.notApplied(items: problems) }
        try commit(data as Data, to: output)
        return try receipt(
            data: data as Data, output: output,
            details: ["{Groups}": container])
    }
}
