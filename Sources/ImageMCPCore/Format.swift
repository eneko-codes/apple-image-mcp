import Foundation

public struct Format: Sendable {
    public init() {}

    static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    static func compact(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    struct Clipper {
        private(set) var notices: [String] = []
        private var longest: [String: Int] = [:]
        private var order: [String] = []
        private var widths: [String: Int] = [:]

        mutating func clip(_ value: Value, field: String, width: Int) -> Value {
            let text = value.stringValue ?? Format.compact(value)
            guard text.count > width else { return value }
            if longest[field] == nil { order.append(field) }
            longest[field] = Swift.max(longest[field] ?? 0, text.count)
            widths[field] = width
            return .string(String(text.prefix(width)) + "…")
        }

        func clippedNotices(readInFull tool: String) -> [String] {
            order.map { field in
                Notice.clipped(field: field, width: widths[field] ?? 0, tool: tool)
                    + " The longest here holds \(longest[field] ?? 0) characters."
            }
        }

        var cutNotices: [String] {
            order.map { field in
                "\(field): " + Notice.cutForGood(limit: widths[field] ?? 0, total: longest[field] ?? 0)
            }
        }
    }

    public func status(
        binaryPath: String, readableTypes: Int, writableTypes: Int,
        folders: [ReachableFolder] = Folders.reachable()
    ) -> String {
        var text = "Image scope: this server can \(Folders.summary(folders)), fixed by the App Sandbox, and nothing else.\n\n"
        text += "binary: \(binaryPath)\nprocess: pid \(ProcessInfo.processInfo.processIdentifier)\n"
        text += "types: \(readableTypes) readable, \(writableTypes) writable\n"
        text += "\nFolders:\n"
        text += folders.map { folder in
            let privacy = folder.isProtectedByPrivacy ? "macOS asks for permission on first use" : "macOS asks for no permission"
            return "  \(folder.path) — \(folder.access), \(privacy)"
        }.joined(separator: "\n")
        text += """


            Limits: a call is abandoned after \(Int(ToolCatalog.callTimeout.components.seconds)) \
            seconds; image_view returns at most \(ToolCatalog.viewByteLimit) bytes and \
            \(ToolCatalog.viewPixelSizeRange.upperBound) pixels on a side; a result holds at \
            most \(ToolStandard.longestResult) characters. Every tool that writes makes a new \
            file and refuses a path that exists.

            Nothing was opened to produce this text, so it shows no permission dialog and cannot say whether \
            macOS lets this server into a folder. A tool that opens an image reports a refusal with the folder \
            named; then open System Settings → Privacy & Security → Files & Folders → apple-image-mcp and turn \
            the folder on (add the server with + first if it is not listed). It takes effect at once. Before \
            macOS 27.3 that list cannot be edited, and the only way is Full Disk Access, which is the whole disk.
            """
        return text
    }

    public func types(
        _ all: [ImageTypeIdentifier], limit: Int, offset: Int, notices: [String]
    ) -> String {
        ToolStandard.page(
            of: all, limit: limit, offset: offset, things: "type identifiers", notices: notices
        ) { rows in
            Self.json(
                .array(
                    rows.map {
                        .object([
                            "identifier": .string($0.identifier), "readable": .bool($0.isReadable),
                            "writable": .bool($0.isWritable),
                        ])
                    }))
        }
    }

    public func properties(
        _ properties: ImageProperties, characterOffset: Int, maxCharacters: Int, notices: [String]
    ) -> String {
        let value: Value = .object([
            "type": properties.type.map { .string($0) } ?? .null,
            "imageCount": .int(properties.imageCount),
            "primaryImageIndex": .int(properties.primaryIndex),
            "index": .int(properties.index),
            "sourceStatus": .string(properties.sourceStatus),
            "imageStatus": .string(properties.imageStatus),
            "containerProperties": properties.container,
            "imageProperties": properties.image,
        ])
        let text = Self.json(value)
        var extra = notices
        if properties.imageCount > 1 {
            extra.append(
                "This file holds \(properties.imageCount) images; image \(properties.index) is shown. Pass index for another."
            )
        }
        return ToolStandard.fitting(maxCharacters) { size in
            let window = ToolStandard.window(
                of: text, characterOffset: characterOffset, maxCharacters: size)
            return ToolStandard.withNotices(extra + [window.notice].compactMap { $0 }, window.text)
        }
    }

    public func tags(
        _ listing: ImageTags, limit: Int, offset: Int, notices: [String]
    ) -> String {
        var extra = notices
        if let count = listing.imageCount, let index = listing.index, count > 1 {
            extra.append(
                "This file holds \(count) images; the metadata of image \(index) is listed. Pass index for another."
            )
        }
        return ToolStandard.fitting(limit) { size in
            let page = Array(listing.tags.dropFirst(offset).prefix(size))
            var clipper = Clipper()
            let rows: [Value] = page.enumerated().map { position, tag in
                var fields: [String: Value] = [
                    "item": .int(offset + position + 1),
                    "path": .string(tag.path), "type": .string(tag.type),
                    "value": clipper.clip(tag.value, field: "value", width: ToolCatalog.tagValueWidth),
                ]
                if let namespace = tag.namespace { fields["namespace"] = .string(namespace) }
                if let prefix = tag.prefix { fields["prefix"] = .string(prefix) }
                if let name = tag.name { fields["name"] = .string(name) }
                if !tag.qualifiers.isEmpty {
                    fields["qualifiers"] = clipper.clip(
                        .array(tag.qualifiers), field: "qualifiers",
                        width: ToolCatalog.tagQualifierWidth)
                }
                return .object(fields)
            }
            let position = Notice.page(
                offset: offset, count: page.count, total: listing.tags.count, things: "tags")
            let body =
                rows.isEmpty
                ? "No tags. That does not prove the file has no metadata: Image I/O lists XMP-style tags only, and image_get_properties shows the property dictionaries."
                : Self.json(.array(rows))
            return ToolStandard.withNotices(
                extra + [position].compactMap { $0 }
                    + clipper.clippedNotices(
                        readInFull: "image_list_metadata_tags with item=<the row's item> (and field, character_offset, max_characters)"),
                body)
        }
    }

    public func wholeTag(
        _ listing: ImageTags, item: Int, field: String, characterOffset: Int, maxCharacters: Int,
        notices: [String]
    ) -> String {
        let tag = listing.tags[item - 1]
        var fields: [String: Value] = ["item": .int(item), "path": .string(tag.path), "type": .string(tag.type)]
        if let namespace = tag.namespace { fields["namespace"] = .string(namespace) }
        if let prefix = tag.prefix { fields["prefix"] = .string(prefix) }
        if let name = tag.name { fields["name"] = .string(name) }
        let member: Value = field == "value" ? tag.value : .array(tag.qualifiers)
        let text = member.stringValue ?? Self.compact(member)
        let heading = "tag \(item) of \(listing.tags.count):"
        return ToolStandard.fitting(maxCharacters) { size in
            let window = ToolStandard.window(
                of: text, characterOffset: characterOffset, maxCharacters: size, label: field)
            let body = [heading, Self.compact(.object(fields)), "\(field):", window.text].joined(separator: "\n")
            return ToolStandard.withNotices(notices + [window.notice].compactMap { $0 }, body)
        }
    }

    public func view(_ image: ViewedImage, withTransform: Bool, notices: [String]) -> String {
        var line =
            "Image \(image.index) of \(image.imageCount): \(image.width)×\(image.height) pixels shown"
        if image.sourceWidth > 0 {
            line += " of \(image.sourceWidth)×\(image.sourceHeight) in the file"
        }
        line += ", \(image.mimeType), \(image.data.count) bytes."
        var extra = notices
        if image.imageCount > 1 {
            extra.append(
                "This file holds \(image.imageCount) images; image \(image.index) is shown. Pass index for another."
            )
        }
        return ToolStandard.withNotices(extra, line)
    }

    public func auxiliary(_ listing: AuxiliaryListing, notices: [String]) -> String {
        var extra = notices
        if listing.imageCount > 1 {
            extra.append(
                "This file holds \(listing.imageCount) images; image \(listing.index) is listed. Pass index for another."
            )
        }
        guard !listing.entries.isEmpty else {
            return ToolStandard.withNotices(
                extra,
                "Image \(listing.index) carries none of the ten auxiliary data types. That is not proof for other images of the file."
            )
        }
        var clipper = Clipper()
        let rows: [Value] = listing.entries.map { entry in
            var fields: [String: Value] = [
                "type": .string(entry.type), "dataDescription": entry.dataDescription,
                "metadata": clipper.clip(
                    entry.metadata, field: "metadata", width: ToolCatalog.auxiliaryMetadataWidth),
                "byteCount": .int(entry.byteCount),
            ]
            if let space = entry.colorSpace { fields["colorSpace"] = .string(space) }
            return .object(fields)
        }
        return ToolStandard.withNotices(extra + clipper.cutNotices, Self.json(.array(rows)))
    }

    public func receipt(_ receipt: ImageReceipt, notices: [String]) -> String {
        var fields: [String: Value] = [
            "path": .string(receipt.path), "bytes": .int(receipt.bytes),
            "imageCount": .int(receipt.images.count),
        ]
        if let type = receipt.type { fields["type"] = .string(type) }
        fields["images"] = .array(
            receipt.images.map { image in
                var item: [String: Value] = [:]
                if let width = image.width { item["width"] = .int(width) }
                if let height = image.height { item["height"] = .int(height) }
                if let depth = image.depth { item["depth"] = .int(depth) }
                if let orientation = image.orientation { item["orientation"] = .int(orientation) }
                if let alpha = image.hasAlpha { item["hasAlpha"] = .bool(alpha) }
                return .object(item)
            })
        var clipper = Clipper()
        for (key, value) in receipt.details.sorted(by: { $0.key < $1.key }) {
            fields[key] = clipper.clip(value, field: key, width: ToolCatalog.receiptDetailWidth)
        }
        var notices = notices
        if receipt.images.count > ToolCatalog.receiptImageLimit,
            let images = fields["images"]?.arrayValue
        {
            fields["images"] = .array(Array(images.prefix(ToolCatalog.receiptImageLimit)))
            notices.append(
                "The receipt lists images 1–\(ToolCatalog.receiptImageLimit) of \(receipt.images.count). Read the others with image_get_properties on path and index."
            )
        }
        return ToolStandard.withNotices(
            notices + clipper.clippedNotices(readInFull: "image_get_properties on the receipt's path"),
            Self.json(.object(fields)))
    }
}
