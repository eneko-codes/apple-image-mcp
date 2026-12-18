import Foundation

public enum ToolCatalog {

    public static let statusName = "image_status"
    public static let listTypeIdentifiersName = "image_list_type_identifiers"
    public static let getPropertiesName = "image_get_properties"
    public static let listMetadataTagsName = "image_list_metadata_tags"
    public static let viewName = "image_view"
    public static let listAuxiliaryDataName = "image_list_auxiliary_data"
    public static let convertName = "image_convert"
    public static let createThumbnailName = "image_create_thumbnail"
    public static let setMetadataName = "image_set_metadata"
    public static let setOrientationName = "image_set_orientation"
    public static let setDateTimeName = "image_set_date_time"
    public static let removeMetadataName = "image_remove_metadata"
    public static let exportXMPName = "image_export_xmp"
    public static let createSequenceName = "image_create_sequence"
    public static let createSpatialPhotoName = "image_create_spatial_photo"

    public static let offsetRange = 0...10_000_000

    public static let typeLimitRange = 1...200
    public static let defaultTypeLimit = 50
    public static let tagLimitRange = 1...60
    public static let defaultTagLimit = 25
    public static let tagValueWidth = 200
    public static let tagQualifierWidth = 200
    public static let tagFields = ["value", "qualifiers"]

    public static let maxCharactersRange = 1...16_000
    public static let defaultMaxCharacters = ToolStandard.usualPage

    public static let imageIndexRange = 0...100_000
    public static let viewPixelSizeRange = 1...1568
    public static let thumbnailPixelSizeRange = 1...16_384
    public static let maxPixelSizeRange = 1...100_000
    public static let qualityRange = 0.0...1.0
    public static let orientationRange = 1...8
    public static let subsampleFactors = [2, 4, 8]
    public static let encodeRequests = EncodeRequest.allCases.map(\.rawValue)
    public static let decodeRequests = DecodeRequest.allCases.map(\.rawValue)
    public static let modelTypes = ["SimplifiedPinhole", "GenericPinhole"]
    public static let tagChangeRange = 1...100
    public static let dictionaryCountRange = 1...50
    public static let dictionaryNameLengths = 3...40
    public static let baselineRange = 0.0...10.0
    public static let receiptImageLimit = 50
    public static let receiptDetailWidth = 4_000
    public static let auxiliaryMetadataWidth = 1_000
    public static let frameCountRange = 1...500
    public static let loopCountRange = 0...65_535
    public static let delayTimeRange = 0.0...3600.0
    public static let disparityRange = -10_000...10_000
    public static let intrinsicsCount = 9
    public static let interlaceTypes = 0...1
    public static let tgaCompressions = 0...1
    public static let pngFilterRange = 0...248
    public static let tiffCompressions = [1, 5, 7, 8, 32_773]

    public static let viewByteLimit = 1_000_000
    public static let viewQuality = 0.85
    public static let viewSmallestPixelSize = 16
    public static let sidecarByteLimit = 20_000_000
    public static let callTimeout = Duration.seconds(120)

    static func argumentNames(of name: String) -> [String] {
        guard let tool = all().first(where: { $0.name == name }),
            case .object(let schema) = tool.inputSchema,
            case .object(let properties)? = schema["properties"]
        else { return [] }
        return properties.keys.sorted()
    }

    static func argumentNames(ofItemsIn argument: String, tool name: String) -> [String] {
        guard let tool = all().first(where: { $0.name == name }),
            case .object(let schema) = tool.inputSchema,
            case .object(let properties)? = schema["properties"],
            case .object(let property)? = properties[argument],
            case .object(let items)? = property["items"],
            case .object(let itemProperties)? = items["properties"]
        else { return [] }
        return itemProperties.keys.sorted()
    }

    public static func all() -> [Tool] {
        [
            status, listTypeIdentifiers, getProperties, listMetadataTags, view,
            listAuxiliaryData, convert, createThumbnail, setMetadata, setOrientation, setDateTime,
            removeMetadata, exportXMP, createSequence, createSpatialPhoto,
        ]
    }

    private static func object(properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": .string("object"),
            "properties": .object(properties),
        ]
        if !required.isEmpty {
            schema["required"] = .array(required.map { .string($0) })
        }
        schema["additionalProperties"] = .bool(false)
        return .object(schema)
    }

    private static func string(_ description: String) -> Value {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func boolean(_ description: String, default fallback: Bool? = nil) -> Value {
        var fields: [String: Value] = [
            "type": .string("boolean"), "description": .string(description),
        ]
        if let fallback { fields["default"] = .bool(fallback) }
        return .object(fields)
    }

    private static func integer(
        _ description: String, range: ClosedRange<Int>, default fallback: Int? = nil
    ) -> Value {
        var fields: [String: Value] = [
            "type": .string("integer"), "description": .string(description),
            "minimum": .int(range.lowerBound), "maximum": .int(range.upperBound),
        ]
        if let fallback { fields["default"] = .int(fallback) }
        return .object(fields)
    }

    private static func number(_ description: String, range: ClosedRange<Double>? = nil) -> Value {
        var fields: [String: Value] = [
            "type": .string("number"), "description": .string(description),
        ]
        if let range {
            fields["minimum"] = .double(range.lowerBound)
            fields["maximum"] = .double(range.upperBound)
        }
        return .object(fields)
    }

    private static func choice(_ description: String, values: [String]) -> Value {
        .object([
            "type": .string("string"), "description": .string(description),
            "enum": .array(values.map { .string($0) }),
        ])
    }

    private static func integerChoice(_ description: String, values: [Int]) -> Value {
        .object([
            "type": .string("integer"), "description": .string(description),
            "enum": .array(values.map { .int($0) }),
        ])
    }

    private static func list(_ description: String, items: Value) -> Value {
        .object(["type": .string("array"), "description": .string(description), "items": items])
    }

    private static let pathHelp = """
        Absolute path of an image file inside ~/Desktop, ~/Documents, ~/Downloads, ~/Pictures \
        or ~/Code, or one starting with ~, such as ~/Pictures/holiday.jpg.
        """

    private static let outputPathHelp = """
        File path (not a web address) of the NEW file this call writes, inside ~/Downloads, \
        the only folder this server can create files in, wherever the source is, such as \
        ~/Downloads/holiday-small.jpg. Nothing may exist there yet, and it cannot be a file this call reads.
        """

    private static let indexHelp = """
        Zero-based index of the image within the file. Default: the primary image \
        (CGImageSourceGetPrimaryImageIndex). A file such as a GIF, a multi-image HEIC or a \
        TIFF holds several.
        """

    private static let typeHelp = """
        Uniform type identifier of the file to write, as image_list_type_identifiers lists \
        in its writable column, for example public.jpeg, public.png, public.heic, \
        public.tiff. The extension of output_path must be one of the type's.
        """

    private static func limit(_ things: String, range: ClosedRange<Int>, default fallback: Int)
        -> Value
    {
        integer(
            "How many \(things) to return, \(range.lowerBound)–\(range.upperBound).",
            range: range, default: fallback)
    }

    private static func offset(_ things: String) -> Value {
        integer(
            "How many \(things) to skip. For the next page pass the offset a notice names.",
            range: ToolCatalog.offsetRange, default: 0)
    }

    private static let readAnnotations = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
    private static let writeAnnotations = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)

    static let status = Tool(
        name: statusName,
        title: "Image folders and permissions",
        description: """
            Reports the folders this server reads, the one it creates files in, and the program's \
            path. It opens no folder and reads no file, so it shows no macOS permission dialog and \
            cannot tell whether macOS lets the server into a folder.

            Returns a header naming ~/Desktop, ~/Documents, ~/Code and ~/Pictures (read) and \
            ~/Downloads (read and new files), the program's path and process ID, how many image \
            types Image I/O reads and writes, one row per folder with its path, its access (read \
            only, or read and create new files) and whether macOS asks for permission, the limits \
            this server works to, and the steps in System Settings to grant a refused folder.
            """,
        inputSchema: object(properties: [:]),
        annotations: readAnnotations, effect: .read, on: "folder")

    static let listTypeIdentifiers = Tool(
        name: listTypeIdentifiersName,
        title: "List image type identifiers",
        description: """
            Lists the uniform type identifiers Image I/O reads on this Mac \
            (CGImageSourceCopyTypeIdentifiers) and writes (CGImageDestinationCopyTypeIdentifiers). \
            It changes nothing.

            Returns one row per identifier, sorted by identifier: identifier, readable, \
            writable. Many readable types, such as WebP, JPEG XL and camera RAW, are not writable.
            """,
        inputSchema: object(properties: [
            "limit": limit("identifiers", range: typeLimitRange, default: defaultTypeLimit),
            "offset": offset("identifiers"),
        ]),
        annotations: readAnnotations, effect: .read, on: "image type")

    static let getProperties = Tool(
        name: getPropertiesName,
        title: "Get image properties",
        description: """
            Reads the property dictionaries of one image file with Image I/O \
            (CGImageSourceCopyProperties and CGImageSourceCopyPropertiesAtIndex): the \
            container's and the chosen image's, including Exif, GPS, TIFF, IPTC, maker-note, \
            DNG, animation timing and Groups dictionaries. It changes nothing.

            Returns one JSON object: type identifier, image count, primary image index, the \
            index read, source and image status, the container properties and the image \
            properties, under Apple's own key names. Data values appear as their byte count. \
            The text is read through a window of \(defaultMaxCharacters) characters by default.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "character_offset": integer(
                    "How many characters of the text to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Size of the window of text to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let listMetadataTags = Tool(
        name: listMetadataTagsName,
        title: "List image metadata tags",
        description: """
            Lists the XMP-style metadata tags of one image (CGImageSourceCopyMetadataAtIndex \
            and CGImageMetadataEnumerateTagsUsingBlock), or of an .xmp sidecar file \
            (CGImageMetadataCreateFromXMPData) when path ends in .xmp. It changes nothing.

            Returns one row per tag in enumeration order: item, path, namespace, prefix, name, \
            type, value and qualifiers. With item, returns that one tag with its value or \
            qualifiers in full.
            """,
        inputSchema: object(
            properties: [
                "path": string(
                    pathHelp
                        + " A path ending in .xmp is read as an XMP packet of at most \(sidecarByteLimit) bytes, and index is then ignored."
                ),
                "index": integer(indexHelp, range: imageIndexRange),
                "rootPath": string(
                    "Path of a structure or array whose members to list, such as dc:subject; a leaf tag has no members. Default: the whole metadata."
                ),
                "EnumerateRecursively": boolean(
                    "Whether to descend into structures and arrays (kCGImageMetadataEnumerateRecursively).",
                    default: true),
                "limit": limit("tags", range: tagLimitRange, default: defaultTagLimit),
                "offset": offset("tags"),
                "item": integer(
                    "Position of one tag to read whole, counting from 1: the item number each row carries. Its value or qualifiers come back in windows. It cannot be combined with limit or offset.",
                    range: 1...offsetRange.upperBound),
                "field": choice(
                    "With item: which clipped member to read, value (default) or qualifiers.",
                    values: tagFields),
                "character_offset": integer(
                    "With item: how many characters of the member to skip.", range: offsetRange,
                    default: 0),
                "max_characters": integer(
                    "With item: size of the window of text to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let view = Tool(
        name: viewName,
        title: "View an image",
        description: """
            Decodes one image with Image I/O (CGImageSourceCreateThumbnailAtIndex), scales it \
            to fit a square of ThumbnailMaxPixelSize pixels, encodes it as JPEG, or as PNG when \
            it has transparency, and returns it as an image. When the encoded file would exceed \
            \(viewByteLimit) bytes the pixel size is reduced by a quarter until it fits. It \
            writes nothing.

            Returns one image and a line giving its pixel size, the source's, the image index \
            and the number of images in the file.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "ThumbnailMaxPixelSize": integer(
                    "Largest width or height of the returned image (kCGImageSourceThumbnailMaxPixelSize).",
                    range: viewPixelSizeRange, default: viewPixelSizeRange.upperBound),
                "CreateThumbnailWithTransform": boolean(
                    "Whether to rotate and scale by the file's orientation and pixel aspect ratio (kCGImageSourceCreateThumbnailWithTransform). Image I/O's own default is false.",
                    default: true),
                "DecodeRequest": choice(
                    "Decode an HDR image as standard (ToSDR) or high dynamic range (ToHDR) (kCGImageSourceDecodeRequest). Omit to leave it to Image I/O.",
                    values: decodeRequests),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let listAuxiliaryData = Tool(
        name: listAuxiliaryDataName,
        title: "List auxiliary image data",
        description: """
            Lists the auxiliary data one image carries (CGImageSourceCopyAuxiliaryDataInfoAtIndex \
            for each of the ten types: depth, disparity, portrait effects matte, five \
            semantic segmentation mattes, HDR gain map and ISO gain map). It changes nothing.

            Returns one entry per type present: the type, its DataDescription, its Metadata \
            tags, its color space and its byte count. The samples themselves are not returned.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let convert = Tool(
        name: convertName,
        title: "Convert an image",
        description: """
            Re-encodes the chosen images of one file into a new file of another type \
            (CGImageDestinationAddImageFromSource, then CGImageDestinationFinalize), with the \
            options below; the source is untouched. Lossy types are re-encoded, so pixels can \
            change; auxiliary data other than a gain map (PreserveGainMap) is not carried, and \
            alpha is composited on white (or BackgroundColor) for a type without alpha. \
            Converting one index extracts one frame.

            Returns a receipt read back from the written file: path, type, bytes and each \
            image's pixel size, depth, orientation and alpha.

            Refuses a type this Mac cannot write, an extension that does not belong to the type, \
            an ImageMaxPixelSize above an image's longest side, and a result that holds a \
            different number of images than asked for.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "type": string(typeHelp),
                "indexes": list(
                    "Zero-based indexes of the images to write, in order. Default: every image of the file.",
                    items: integer("An image index.", range: imageIndexRange)),
                "LossyCompressionQuality": number(
                    "Quality from \(qualityRange.lowerBound) to \(qualityRange.upperBound); 1 asks for lossless where the type offers it (kCGImageDestinationLossyCompressionQuality).",
                    range: qualityRange),
                "ImageMaxPixelSize": integer(
                    "Fit the image inside a square of this many pixels (kCGImageDestinationImageMaxPixelSize). Image I/O only shrinks; there is no width by height or crop.",
                    range: maxPixelSizeRange),
                "BackgroundColor": string(
                    "\"#RRGGBB\" color to composite transparency against when the type has no alpha (kCGImageDestinationBackgroundColor). Default white."
                ),
                "EmbedThumbnail": boolean(
                    "Embed a thumbnail in JPEG and HEIF (kCGImageDestinationEmbedThumbnail)."),
                "OptimizeColorForSharing": boolean(
                    "Convert to a color space compatible with older devices (kCGImageDestinationOptimizeColorForSharing)."
                ),
                "PreserveGainMap": boolean(
                    "Keep a HEIF-embedded gain map; without it HDR is dropped (kCGImageDestinationPreserveGainMap)."
                ),
                "EncodeRequest": choice(
                    "HDR encoding request (kCGImageDestinationEncodeRequest): ToSDR, ToISOHDR or ToISOGainmap. Support depends on the type.",
                    values: encodeRequests),
                "PNGInterlaceType": integer(
                    "PNG interlace: 0 none, 1 Adam7 (kCGImagePropertyPNGInterlaceType).",
                    range: interlaceTypes),
                "PNGCompressionFilter": integer(
                    "PNG filter bit mask (kCGImagePropertyPNGCompressionFilter): 0 no filters, 8 None, 16 Sub, 32 Up, 64 Average, 128 Paeth, 248 all; add values to combine.",
                    range: pngFilterRange),
                "TGACompression": integer(
                    "TGA: 0 none, 1 run-length (kCGImagePropertyTGACompression).",
                    range: tgaCompressions),
                "TIFFCompression": integerChoice(
                    "TIFF compression scheme (kCGImagePropertyTIFFCompression): 1 none, 5 LZW, 7 JPEG, 8 Deflate, 32773 PackBits.",
                    values: tiffCompressions),
                "JFIFIsProgressive": boolean(
                    "JPEG: write a progressive file (kCGImagePropertyJFIFIsProgressive)."),
            ], required: ["path", "output_path", "type"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let createThumbnail = Tool(
        name: createThumbnailName,
        title: "Create a thumbnail file",
        description: """
            Makes a thumbnail of one image (CGImageSourceCreateThumbnailAtIndex) and writes it \
            as a new file of the given type (CGImageDestinationAddImage); the source is \
            untouched. Without CreateThumbnailFromImageIfAbsent or CreateThumbnailFromImageAlways Image I/O is documented to use \
            only a thumbnail already embedded in the file, and the call fails when it makes none.

            Returns a receipt read back from the written file: path, type, bytes, pixel size, \
            depth, orientation and alpha.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "type": string(typeHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "ThumbnailMaxPixelSize": integer(
                    "Largest width or height of the thumbnail (kCGImageSourceThumbnailMaxPixelSize). Without it a generated thumbnail can be full size.",
                    range: thumbnailPixelSizeRange),
                "CreateThumbnailFromImageIfAbsent": boolean(
                    "Generate a thumbnail from the full image when the file embeds none (kCGImageSourceCreateThumbnailFromImageIfAbsent)."
                ),
                "CreateThumbnailFromImageAlways": boolean(
                    "Generate the thumbnail from the full image even when one is embedded (kCGImageSourceCreateThumbnailFromImageAlways)."
                ),
                "CreateThumbnailWithTransform": boolean(
                    "Rotate and scale by the file's orientation and pixel aspect ratio (kCGImageSourceCreateThumbnailWithTransform). Image I/O's own default is false."
                ),
                "SubsampleFactor": integerChoice(
                    "Decode at 1/2, 1/4 or 1/8 size where the type supports it: JPEG, HEIF, TIFF and PNG; elsewhere, or when unsupported, a larger image may result (kCGImageSourceSubsampleFactor).",
                    values: subsampleFactors),
            ], required: ["path", "output_path", "type", "ThumbnailMaxPixelSize"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let setMetadata = Tool(
        name: setMetadataName,
        title: "Set image metadata",
        description: """
            Writes metadata tags into a new copy of one image without re-encoding its pixels \
            (CGImageMetadataCreateMutable, CGImageMetadataSetValueWithPath or \
            CGImageMetadataSetValueMatchingImageProperty, then CGImageDestinationCopyImageSource \
            with Metadata and MergeMetadata); every other tag is kept. The copy has the \
            source's type. Image I/O copies JPEG, PNG, TIFF, PSD and HEIC this way and refuses AVIF, \
            GIF, JPEG 2000, BMP, OpenEXR and PDF. A tag set to null is removed.

            Returns a receipt read back from the written file, after every requested tag was \
            found there with its value.

            Refuses, writing nothing, when a requested tag is missing or different in the \
            result; outside JPEG, Image I/O often accepts the call and keeps the value a file already holds.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "tags": list(
                    "The tags to set, \(tagChangeRange.lowerBound)–\(tagChangeRange.upperBound). Each is either {path, value} with an XMP path such as dc:creator or exif:UserComment, or {dictionaryName, propertyName, value} naming an image property such as {TIFF} and Artist.",
                    items: object(properties: [
                        "path": string("XMP tag path: prefix:name, with a registered prefix."),
                        "dictionaryName": string(
                            "Property dictionary, as image_get_properties shows it, for example {TIFF}, {Exif} or {GPS}."
                        ),
                        "propertyName": string("Property in that dictionary, for example Artist."),
                        "value": .object([
                            "description": .string(
                                "String, number, boolean or list of strings; null removes the tag.")
                        ]),
                    ])),
                "namespaces": list(
                    "XML namespaces to register before a custom prefix is used (CGImageMetadataRegisterNamespaceForPrefix).",
                    items: object(
                        properties: [
                            "uri": string("Namespace URI, for example http://example.com/ns/."),
                            "prefix": string("Prefix to register for it, for example acme."),
                        ], required: ["uri", "prefix"])),
            ], required: ["path", "output_path", "tags"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let setOrientation = Tool(
        name: setOrientationName,
        title: "Set image orientation",
        description: """
            Writes the orientation tag into a new copy of one image without re-encoding \
            (CGImageDestinationCopyImageSource with kCGImageDestinationOrientation). Pixels \
            are not rotated; viewers rotate by the tag. The copy has the source's type, which must \
            be JPEG, PNG, TIFF, PSD or HEIC.

            Returns a receipt read back from the written file, after its Orientation was found \
            to equal the request.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "Orientation": integer(
                    "Exif orientation, 1 to 8 (1 upright, 3 turned 180°, 6 turned 90° clockwise, 8 turned 90° counterclockwise).",
                    range: orientationRange),
            ], required: ["path", "output_path", "Orientation"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let setDateTime = Tool(
        name: setDateTimeName,
        title: "Set image date and time",
        description: """
            Writes a capture date into a new copy of one image without re-encoding \
            (CGImageDestinationCopyImageSource with kCGImageDestinationDateTime). Image I/O \
            sets the Exif DateTimeOriginal and DateTimeDigitized and the TIFF DateTime. The \
            copy has the source's type, which must be JPEG, PNG, TIFF, PSD or HEIC.

            Returns a receipt read back from the written file, with the date fields found there.

            Refuses, writing nothing, when no date field of the result holds the requested date.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "DateTime": string(
                    "The date in Exif form 2021:05:06 07:08:09 or ISO 8601 form 2021-05-06T07:08:09, without a time zone."
                ),
            ], required: ["path", "output_path", "DateTime"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let removeMetadata = Tool(
        name: removeMetadataName,
        title: "Remove image metadata",
        description: """
            Re-encodes every image of one file into a new copy of the same type with the \
            chosen metadata removed (CGImageDestinationAddImageFromSource with a null value per \
            dictionary, ShouldExcludeGPS and ShouldExcludeXMP). Image I/O does not document this \
            route as lossless, so a lossy type such as JPEG may be re-encoded and its pixels can \
            change; auxiliary data is not carried. GPS exclusion cannot filter location data \
            held in a maker note or in custom XMP.

            Returns a receipt read back from the written file, with the property dictionaries \
            each image still holds.

            Refuses, writing nothing, when the result still holds an entry of a requested dictionary \
            that an encode of the bare pixels would not hold (Orientation is kept), a GPS tag, or \
            an XMP tag outside the Exif and TIFF namespaces when ShouldExcludeXMP is set. PNG and PSD keep \
            IPTC and TIFF values stored in XMP, so asking for those is refused there.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "dictionaries": list(
                    "Property dictionaries to remove, at most \(dictionaryCountRange.upperBound), each \(dictionaryNameLengths.lowerBound)–\(dictionaryNameLengths.upperBound) characters in braces, named as image_get_properties shows them, for example {Exif}, {GPS}, {TIFF}, {IPTC}.",
                    items: string("A dictionary name in braces.")),
                "ShouldExcludeGPS": boolean(
                    "Leave GPS out of the Exif data and its XMP equivalents (kCGImageMetadataShouldExcludeGPS)."
                ),
                "ShouldExcludeXMP": boolean(
                    "Do not write an XMP packet (kCGImageMetadataShouldExcludeXMP)."),
            ], required: ["path", "output_path"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let exportXMP = Tool(
        name: exportXMPName,
        title: "Export image metadata as XMP",
        description: """
            Serializes the metadata of one image as an XMP packet (CGImageSourceCopyMetadataAtIndex, \
            then CGImageMetadataCreateXMPData) and writes it as a new .xmp sidecar file. The \
            source is untouched.

            Returns a receipt with the path, the byte count and the number of tags, after the \
            packet was parsed back and held every tag of the image.
            """,
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "output_path": string(outputPathHelp + " It must end in .xmp."),
            ], required: ["path", "output_path"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let createSequence = Tool(
        name: createSequenceName,
        title: "Create an image sequence",
        description: """
            Writes the primary image of each source file, in order, as the frames of one new \
            file (CGImageDestinationCreateWithData with the frame count, SetProperties, \
            AddImageFromSource). com.compuserve.gif, public.png (animated PNG) and \
            public.heics carry LoopCount and DelayTime; other writable types that hold \
            several images, such as public.tiff, take neither. Animated PNG and HEICS need frames \
            of one pixel size. Image I/O raises a delay below \
            0.1 s to 0.1 s for GIF and HEICS and below 0.05 s for APNG.

            Returns a receipt read back from the written file: its frame count and the animation \
            dictionary Image I/O reports, with the clamped and unclamped delays.

            Refuses a result that holds a different number of frames than sources.
            """,
        inputSchema: object(
            properties: [
                "paths": list(
                    "Source images, \(frameCountRange.lowerBound)–\(frameCountRange.upperBound), each checked like path.",
                    items: string("Path of one source image.")),
                "output_path": string(outputPathHelp),
                "type": string(typeHelp),
                "LoopCount": integer(
                    "Times the animation plays; 0 repeats forever (kCGImagePropertyGIFLoopCount and its APNG and HEICS equivalents).",
                    range: loopCountRange),
                "DelayTime": list(
                    "Seconds each frame shows (kCGImagePropertyGIFDelayTime and equivalents), one per source, in order.",
                    items: number("Seconds.", range: delayTimeRange)),
            ], required: ["paths", "output_path", "type"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let createSpatialPhoto = Tool(
        name: createSpatialPhotoName,
        title: "Create a spatial photo",
        description: """
            Packages a left-eye and a right-eye image of equal pixel size as one stereo HEIC \
            spatial photo, as in Apple's sample (CGImageDestinationAddImageFromSource with a \
            stereo pair group, camera extrinsics and a camera model). The left camera sits at \
            the origin, the right one baseline metres along +x, with identity rotation; the \
            left image is the primary one. The intrinsics are written as given.

            Returns a receipt read back from the written file, with the stereo pair group of \
            each image.

            Refuses images of different pixel sizes, and a result whose images are not flagged \
            left and right with the requested disparity adjustment.
            """,
        inputSchema: object(
            properties: [
                "left": string("Left-eye image. " + pathHelp),
                "right": string("Right-eye image. " + pathHelp),
                "output_path": string(outputPathHelp + " It must end in .heic."),
                "baseline": number(
                    "Distance between the two cameras in metres, above 0 and up to \(baselineRange.upperBound), written as the right camera's x position; for example 0.064.",
                    range: baselineRange),
                "Intrinsics": list(
                    "The 3×3 camera intrinsics matrix in row order, \(intrinsicsCount) numbers: focalLengthX, 0, principalPointX, 0, focalLengthY, principalPointY, 0, 0, 1, in pixels (kIIOCameraModel_Intrinsics).",
                    items: number("One matrix entry.")),
                "ModelType": choice(
                    "Camera model type (kIIOCameraModel_ModelType). Default SimplifiedPinhole.",
                    values: modelTypes),
                "GroupImageDisparityAdjustment": integer(
                    "Disparity adjustment as a signed integer: the fraction of the image width times 10000, so 200 is +2 % (kCGImagePropertyGroupImageDisparityAdjustment).",
                    range: disparityRange),
            ],
            required: [
                "left", "right", "output_path", "baseline", "Intrinsics",
                "GroupImageDisparityAdjustment",
            ]),
        annotations: writeAnnotations, effect: .create, on: "image file")
}
