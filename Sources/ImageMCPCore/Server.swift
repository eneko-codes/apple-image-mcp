import Foundation

public enum ImageMCPServer {

    public static let name = "apple-image-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Reads, converts and edits image files on this Mac through Image I/O. No network, no \
        pixel editing: Image I/O has no crop, rotation or filters.

        HOW RESULTS ARE BOUNDED. Every listing returns one page and says, in its first lines, \
        how many exist and the exact argument that returns the next page: limit and offset. \
        image_get_properties returns a window of text: character_offset and max_characters \
        read through it. image_view returns one image of at most \
        \(ToolCatalog.viewPixelSizeRange.upperBound) pixels and \(ToolCatalog.viewByteLimit) \
        bytes. A count, an offset or a size outside its range is moved and reported; an image \
        index outside the file is refused. An argument a tool does not list is refused.

        NAMES. Paging and file arguments are snake_case. Image I/O options carry Apple's \
        constant name without its kCGImage prefix and group word: LossyCompressionQuality, \
        ThumbnailMaxPixelSize, ShouldExcludeGPS. Properties and tags come back under Apple's \
        own keys, such as {Exif} and PixelWidth. index is zero-based; without it the primary \
        image is used.

        READING. image_get_properties shows the property dictionaries; image_list_metadata_tags \
        the XMP-style tags, also of a .xmp sidecar (item reads one tag in full); image_list_auxiliary_data the depth, matte \
        and gain-map data an image carries; image_list_type_identifiers what this Mac reads \
        and writes. Many readable types, such as WebP, JPEG XL and camera RAW, are not writable.

        FOLDERS. It reads ~/Desktop, ~/Documents, ~/Downloads, ~/Pictures and ~/Code, and \
        creates new files only in ~/Downloads. image_status names them.

        WRITING. Every tool that writes takes output_path inside ~/Downloads, creates a NEW file there and never \
        touches its source; an existing file is never replaced. Each reads its result back and \
        refuses when what was asked is not there. image_convert, image_create_thumbnail, \
        image_create_sequence and image_create_spatial_photo re-encode. image_set_metadata, \
        image_set_orientation and image_set_date_time rewrite metadata without re-encoding, but \
        only for JPEG, PNG, TIFF, PSD and HEIC. image_remove_metadata re-encodes, so a lossy \
        type may change its pixels. image_export_xmp writes a .xmp sidecar. Orientation is a \
        tag: pixels are not rotated.

        A call that runs longer than \(Int(ToolCatalog.callTimeout.components.seconds)) seconds \
        is abandoned; for a tool that writes, the file may still have been written.
        """

    public static func run(store: any ImageStore = SystemImageStore()) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: ImageTools(store: store), log: CallLog(server: name).append))
    }

    public static func handler(tools: ImageTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
