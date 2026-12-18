import Foundation

public protocol ImageStore: Sendable {
    func canonicalise(_ path: String) throws -> CanonicalPath

    func probe(_ path: String) -> FolderState

    func typeIdentifiers() -> [ImageTypeIdentifier]

    func properties(_ path: ScopedPath, index: Int?) throws -> ImageProperties

    func metadataTags(
        _ path: ScopedPath, index: Int?, rootPath: String?, recursive: Bool
    ) throws -> ImageTags

    func view(
        _ path: ScopedPath, index: Int?, maxPixelSize: Int, withTransform: Bool,
        decodeRequest: DecodeRequest?
    ) throws -> ViewedImage

    func auxiliaryData(_ path: ScopedPath, index: Int?) throws -> AuxiliaryListing

    func convert(_ path: ScopedPath, request: ConvertRequest, to output: WriteScopedPath) throws
        -> ImageReceipt

    func createThumbnail(_ path: ScopedPath, request: ThumbnailRequest, to output: WriteScopedPath)
        throws -> ImageReceipt

    func setMetadata(
        _ path: ScopedPath, changes: [MetadataChange], namespaces: [MetadataNamespace],
        to output: WriteScopedPath
    ) throws -> ImageReceipt

    func setOrientation(_ path: ScopedPath, orientation: Int, to output: WriteScopedPath) throws
        -> ImageReceipt

    func setDateTime(_ path: ScopedPath, dateTime: String, to output: WriteScopedPath) throws
        -> ImageReceipt

    func removeMetadata(_ path: ScopedPath, request: RemovalRequest, to output: WriteScopedPath)
        throws -> ImageReceipt

    func exportXMP(_ path: ScopedPath, index: Int?, to output: WriteScopedPath) throws
        -> ImageReceipt

    func createSequence(
        _ frames: [SequenceFrame], request: SequenceRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt

    func createSpatialPhoto(
        left: ScopedPath, right: ScopedPath, request: SpatialRequest, to output: WriteScopedPath
    ) throws -> ImageReceipt
}
