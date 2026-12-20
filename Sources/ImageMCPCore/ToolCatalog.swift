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

    private static let pathHelp = "Absolute path of an image file, or one starting with ~."

    private static let outputPathHelp = "Path of the new file, inside ~/Downloads; nothing may exist there yet."

    private static let indexHelp = "Index of the image within the file, counted from 0; omitted, the primary image."

    private static let typeHelp = "Uniform type identifier of the file to write."

    private static func limit(_ things: String, range: ClosedRange<Int>, default fallback: Int)
        -> Value
    {
        integer("\(things) to return.", range: range, default: fallback)
    }

    private static func offset(_ things: String) -> Value {
        integer("\(things) to skip.", range: ToolCatalog.offsetRange, default: 0)
    }

    private static let readAnnotations = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
    private static let writeAnnotations = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)

    static let status = Tool(
        name: statusName,
        title: "Image folders and permissions",
        description: "Shows the folders this server reads, the one it creates files in, and the program's path.",
        inputSchema: object(properties: [:]),
        annotations: readAnnotations, effect: .read, on: "folder")

    static let listTypeIdentifiers = Tool(
        name: listTypeIdentifiersName,
        title: "List image type identifiers",
        description: "Lists the image type identifiers this Mac can read and write.",
        inputSchema: object(properties: [
            "limit": limit("Identifiers", range: typeLimitRange, default: defaultTypeLimit),
            "offset": offset("Identifiers"),
        ]),
        annotations: readAnnotations, effect: .read, on: "image type")

    static let getProperties = Tool(
        name: getPropertiesName,
        title: "Get image properties",
        description: "Reads the property dictionaries of an image file: Exif, GPS, TIFF, IPTC and the rest.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "character_offset": integer("Characters to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let listMetadataTags = Tool(
        name: listMetadataTagsName,
        title: "List image metadata tags",
        description: "Lists the XMP metadata tags of an image, or of an .xmp sidecar file.",
        inputSchema: object(
            properties: [
                "path": string("Image file, or an .xmp sidecar file. \(pathHelp)"),
                "index": integer(indexHelp, range: imageIndexRange),
                "rootPath": string("XMP path of a structure or array whose members to list; omitted, the whole metadata."),
                "EnumerateRecursively": boolean("Descend into structures and arrays.", default: true),
                "limit": limit("Tags", range: tagLimitRange, default: defaultTagLimit),
                "offset": offset("Tags"),
                "item": integer(
                    "Item number of one tag to read whole, as each row carries it.",
                    range: 1...offsetRange.upperBound),
                "field": choice("Which member of the tag to read whole.", values: tagFields),
                "character_offset": integer("Characters of the member to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters of the member to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let view = Tool(
        name: viewName,
        title: "View an image",
        description: "Shows one image of a file, scaled down to fit a size the client can take.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "ThumbnailMaxPixelSize": integer(
                    "Largest width or height of the image shown.",
                    range: viewPixelSizeRange, default: viewPixelSizeRange.upperBound),
                "CreateThumbnailWithTransform": boolean(
                    "Rotate and scale by the file's orientation and pixel aspect ratio.",
                    default: true),
                "DecodeRequest": choice("Decode an HDR image as standard or as high dynamic range.", values: decodeRequests),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let listAuxiliaryData = Tool(
        name: listAuxiliaryDataName,
        title: "List auxiliary image data",
        description: "Lists the auxiliary data an image carries: depth, disparity, mattes and gain maps.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
            ], required: ["path"]),
        annotations: readAnnotations, effect: .read, on: "image file")

    static let convert = Tool(
        name: convertName,
        title: "Convert an image",
        description: "Writes a new file that re-encodes the chosen images of a file as another type, leaving the source as it is.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "type": string(typeHelp),
                "indexes": list(
                    "Indexes of the images to write, counted from 0, in order; omitted, every image.",
                    items: integer("An image index.", range: imageIndexRange)),
                "LossyCompressionQuality": number(
                    "Quality; 1 asks for lossless where the type offers it.",
                    range: qualityRange),
                "ImageMaxPixelSize": integer(
                    "Shrink each image to fit a square of this many pixels.",
                    range: maxPixelSizeRange),
                "BackgroundColor": string("\"#RRGGBB\" color to composite transparency against; omitted, white."),
                "EmbedThumbnail": boolean("Embed a thumbnail in JPEG and HEIF."),
                "OptimizeColorForSharing": boolean("Convert to a color space compatible with older devices."),
                "PreserveGainMap": boolean("Keep a HEIF-embedded gain map."),
                "EncodeRequest": choice("HDR encoding request.", values: encodeRequests),
                "PNGInterlaceType": integer("PNG interlace: 0 none, 1 Adam7.", range: interlaceTypes),
                "PNGCompressionFilter": integer("PNG filter bit mask; add values to combine.", range: pngFilterRange),
                "TGACompression": integer("TGA compression: 0 none, 1 run-length.", range: tgaCompressions),
                "TIFFCompression": integerChoice("TIFF compression: 1 none, 5 LZW, 7 JPEG, 8 Deflate, 32773 PackBits.", values: tiffCompressions),
                "JFIFIsProgressive": boolean("Write a progressive JPEG."),
            ], required: ["path", "output_path", "type"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let createThumbnail = Tool(
        name: createThumbnailName,
        title: "Create a thumbnail file",
        description: "Writes a thumbnail of an image as a new file of the given type, leaving the source as it is.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "type": string(typeHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "ThumbnailMaxPixelSize": integer("Largest width or height of the thumbnail.", range: thumbnailPixelSizeRange),
                "CreateThumbnailFromImageIfAbsent": boolean("Generate the thumbnail from the full image when the file embeds none."),
                "CreateThumbnailFromImageAlways": boolean("Generate the thumbnail from the full image even when one is embedded."),
                "CreateThumbnailWithTransform": boolean("Rotate and scale by the file's orientation and pixel aspect ratio."),
                "SubsampleFactor": integerChoice("Decode at 1/factor size where the type supports it.", values: subsampleFactors),
            ], required: ["path", "output_path", "type", "ThumbnailMaxPixelSize"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let setMetadata = Tool(
        name: setMetadataName,
        title: "Set image metadata",
        description: "Writes a new copy of an image with metadata tags set, without re-encoding its pixels.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "tags": list(
                    "Tags to set, each by XMP path or by property dictionary and name.",
                    items: object(properties: [
                        "path": string("XMP tag path, prefix:name, with a registered prefix."),
                        "dictionaryName": string("Property dictionary in braces, as the image's properties show it."),
                        "propertyName": string("Property in that dictionary."),
                        "value": .object([
                            "description": .string(
                                "String, number, boolean or list of strings; null removes the tag.")
                        ]),
                    ])),
                "namespaces": list(
                    "XML namespaces to register before a custom prefix is used.",
                    items: object(
                        properties: [
                            "uri": string("Namespace URI."),
                            "prefix": string("Prefix to register for it."),
                        ], required: ["uri", "prefix"])),
            ], required: ["path", "output_path", "tags"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let setOrientation = Tool(
        name: setOrientationName,
        title: "Set image orientation",
        description: "Writes a new copy of an image with its orientation tag set; the pixels are not rotated.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "Orientation": integer(
                    "Exif orientation: 1 upright, 3 turned 180°, 6 turned 90° clockwise, 8 turned 90° counterclockwise.",
                    range: orientationRange),
            ], required: ["path", "output_path", "Orientation"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let setDateTime = Tool(
        name: setDateTimeName,
        title: "Set image date and time",
        description: "Writes a new copy of an image with its capture date set, without re-encoding.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "output_path": string(outputPathHelp),
                "DateTime": string("The date as 2021:05:06 07:08:09 or 2021-05-06T07:08:09, without a time zone."),
            ], required: ["path", "output_path", "DateTime"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let removeMetadata = Tool(
        name: removeMetadataName,
        title: "Remove image metadata",
        description: "Writes a new copy of an image with chosen metadata removed, re-encoding its pixels.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "expected_name": string("The file name the image at path has now."),
                "output_path": string(outputPathHelp),
                "dictionaries": list(
                    "Property dictionaries to remove, in braces.",
                    items: string("A dictionary name in braces.")),
                "ShouldExcludeGPS": boolean("Leave GPS out of the Exif data and its XMP equivalents."),
                "ShouldExcludeXMP": boolean("Write no XMP packet."),
            ], required: ["path", "expected_name", "output_path"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let exportXMP = Tool(
        name: exportXMPName,
        title: "Export image metadata as XMP",
        description: "Writes the metadata of an image as a new .xmp sidecar file.",
        inputSchema: object(
            properties: [
                "path": string(pathHelp),
                "index": integer(indexHelp, range: imageIndexRange),
                "output_path": string("Path of the new .xmp file, inside ~/Downloads; nothing may exist there yet."),
            ], required: ["path", "output_path"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let createSequence = Tool(
        name: createSequenceName,
        title: "Create an image sequence",
        description: "Writes a new file holding the primary image of each source file as one frame.",
        inputSchema: object(
            properties: [
                "paths": list(
                    "Source images, one per frame.",
                    items: string("Path of one source image.")),
                "output_path": string(outputPathHelp),
                "type": string(typeHelp),
                "LoopCount": integer("Times the animation plays; 0 repeats forever.", range: loopCountRange),
                "DelayTime": list(
                    "Seconds each frame shows, one per source, in order.",
                    items: number("Seconds.", range: delayTimeRange)),
            ], required: ["paths", "output_path", "type"]),
        annotations: writeAnnotations, effect: .create, on: "image file")

    static let createSpatialPhoto = Tool(
        name: createSpatialPhotoName,
        title: "Create a spatial photo",
        description: "Writes a stereo HEIC spatial photo from a left-eye and a right-eye image of equal pixel size.",
        inputSchema: object(
            properties: [
                "left": string("Left-eye image. " + pathHelp),
                "right": string("Right-eye image. " + pathHelp),
                "output_path": string("Path of the new .heic file, inside ~/Downloads; nothing may exist there yet."),
                "baseline": number("Distance between the two cameras in metres.", range: baselineRange),
                "Intrinsics": list(
                    "The 3×3 camera intrinsics matrix in row order, in pixels.",
                    items: number("One matrix entry.")),
                "ModelType": .object([
                    "type": .string("string"), "description": .string("Camera model type."),
                    "enum": .array(modelTypes.map { .string($0) }), "default": .string("SimplifiedPinhole"),
                ]),
                "GroupImageDisparityAdjustment": integer(
                    "Disparity adjustment: the fraction of the image width times 10000.",
                    range: disparityRange),
            ],
            required: [
                "left", "right", "output_path", "baseline", "Intrinsics",
                "GroupImageDisparityAdjustment",
            ]),
        annotations: writeAnnotations, effect: .create, on: "image file")
}
