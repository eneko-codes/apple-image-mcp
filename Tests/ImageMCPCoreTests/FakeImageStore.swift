import Foundation

@testable import ImageMCPCore

class FakeImageStore: ImageStore, @unchecked Sendable {

    var resolutions: [String: String] = [:]
    var touched = false
    var lastConvert: ConvertRequest?
    var lastThumbnail: ThumbnailRequest?
    var lastChanges: [MetadataChange] = []
    var lastNamespaces: [MetadataNamespace] = []
    var lastRemoval: RemovalRequest?
    var lastSequence: (frames: [SequenceFrame], request: SequenceRequest)?
    var lastSpatial: SpatialRequest?
    var lastOrientation: Int?
    var lastDateTime: String?
    var lastIndex: Int?
    var lastView: (maxPixelSize: Int, transform: Bool, decode: DecodeRequest?)?
    var receiptImages = 1
    var receiptDetails: [String: Value] = [:]
    var tags: [ImageTag] = []
    var types: [ImageTypeIdentifier] = []
    var propertiesResult = ImageProperties(
        type: "public.jpeg", imageCount: 1, primaryIndex: 0, index: 0, sourceStatus: "complete",
        imageStatus: "complete", container: .object(["FileSize": .int(10)]),
        image: .object(["PixelWidth": .int(8)]))

    func canonicalise(_ path: String) throws -> CanonicalPath {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(name: "path", reason: "it is not absolute")
        }
        let standard = (expanded as NSString).standardizingPath
        for (from, to) in resolutions where standard == from || standard.hasPrefix(from + "/") {
            return CanonicalPath(path: to + standard.dropFirst(from.count))
        }
        return CanonicalPath(path: standard)
    }

    func probe(_ path: String) -> FolderState { .reachable }

    func typeIdentifiers() -> [ImageTypeIdentifier] { types }

    func properties(_ path: ScopedPath, index: Int?) throws -> ImageProperties {
        touched = true
        lastIndex = index
        return propertiesResult
    }

    func metadataTags(_ path: ScopedPath, index: Int?, rootPath: String?, recursive: Bool) throws
        -> ImageTags
    {
        touched = true
        return ImageTags(tags: tags, source: "image", imageCount: 1, index: 0)
    }

    func view(
        _ path: ScopedPath, index: Int?, maxPixelSize: Int, withTransform: Bool,
        decodeRequest: DecodeRequest?
    ) throws -> ViewedImage {
        touched = true
        lastView = (maxPixelSize, withTransform, decodeRequest)
        return ViewedImage(
            data: Data([1, 2, 3]), mimeType: "image/jpeg", width: 4, height: 2, sourceWidth: 8,
            sourceHeight: 4, imageCount: 1, index: 0)
    }

    func auxiliaryData(_ path: ScopedPath, index: Int?) throws -> AuxiliaryListing {
        touched = true
        return AuxiliaryListing(entries: [], imageCount: 1, index: 0)
    }

    private func receipt(_ output: WriteScopedPath) -> ImageReceipt {
        touched = true
        return ImageReceipt(
            path: output.path, type: "public.jpeg", bytes: 3,
            images: Array(
                repeating: ImageFacts(width: 1, height: 1, depth: 8, orientation: 1, hasAlpha: false),
                count: receiptImages),
            details: receiptDetails)
    }

    func convert(_ path: ScopedPath, request: ConvertRequest, to output: WriteScopedPath) throws
        -> ImageReceipt
    {
        lastConvert = request
        return receipt(output)
    }

    func createThumbnail(_ path: ScopedPath, request: ThumbnailRequest, to output: WriteScopedPath)
        throws -> ImageReceipt
    {
        lastThumbnail = request
        return receipt(output)
    }

    func setMetadata(
        _ path: ScopedPath, changes: [MetadataChange], namespaces: [MetadataNamespace],
        to output: WriteScopedPath
    ) throws -> ImageReceipt {
        lastChanges = changes
        lastNamespaces = namespaces
        return receipt(output)
    }

    func setOrientation(_ path: ScopedPath, orientation: Int, to output: WriteScopedPath) throws
        -> ImageReceipt
    {
        lastOrientation = orientation
        return receipt(output)
    }

    func setDateTime(_ path: ScopedPath, dateTime: String, to output: WriteScopedPath) throws
        -> ImageReceipt
    {
        lastDateTime = dateTime
        return receipt(output)
    }

    func removeMetadata(_ path: ScopedPath, request: RemovalRequest, to output: WriteScopedPath)
        throws -> ImageReceipt
    {
        lastRemoval = request
        return receipt(output)
    }

    func exportXMP(_ path: ScopedPath, index: Int?, to output: WriteScopedPath) throws
        -> ImageReceipt
    {
        receipt(output)
    }

    func createSequence(
        _ frames: [SequenceFrame], request: SequenceRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt {
        lastSequence = (frames, request)
        return receipt(output)
    }

    func createSpatialPhoto(
        left: ScopedPath, right: ScopedPath, request: SpatialRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt {
        lastSpatial = request
        return receipt(output)
    }
}

func scopedTools(_ store: FakeImageStore = FakeImageStore()) -> ImageTools {
    ImageTools(store: store, log: { _ in })
}

func namingItsSource(_ name: String, _ arguments: [String: Value]) -> [String: Value] {
    var given = arguments
    if name == ToolCatalog.removeMetadataName, given["expected_name"] == nil, let path = given["path"]?.stringValue {
        given["expected_name"] = .string(URL(fileURLWithPath: path).lastPathComponent)
    }
    return given
}

func call(_ tools: ImageTools, _ name: String, _ arguments: [String: Value]) async -> ToolOutput {
    await tools.handle(ToolCall(name: name, arguments: namingItsSource(name, arguments)))
}
