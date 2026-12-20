import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ImageMCPCore

struct Workspace {
    let readFolder: URL
    let writeFolder: URL
    let tools: ImageTools

    init() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(
            "apple-image-mcp-tests-\(UUID().uuidString)")
        readFolder = base.appendingPathComponent("in")
        writeFolder = base.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: readFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: writeFolder, withIntermediateDirectories: true)
        tools = ImageTools(store: SystemImageStore(), log: { _ in })
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: readFolder.deletingLastPathComponent())
    }

    func input(_ name: String) -> String { readFolder.appendingPathComponent(name).path }
    func output(_ name: String) -> String { writeFolder.appendingPathComponent(name).path }

    func image(width: Int, height: Int, alpha: Bool = false, seed: Int = 0) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
        for stripe in 0..<16 {
            context.setFillColor(
                red: CGFloat((stripe * 7 + seed) % 16) / 16, green: CGFloat(stripe) / 16, blue: 0.4,
                alpha: alpha && stripe % 2 == 0 ? 0.2 : 1)
            context.fill(CGRect(x: stripe * width / 16, y: 0, width: width / 16 + 1, height: height))
        }
        return context.makeImage()!
    }

    static var invented: [CFString: Any] { [
        kCGImagePropertyOrientation: 1,
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 10.5, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 20.25, kCGImagePropertyGPSLongitudeRef: "E",
        ],
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: "2020:01:02 03:04:05",
            kCGImagePropertyExifUserComment: "invented",
        ],
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFMake: "ACME", kCGImagePropertyTIFFArtist: "user",
        ],
        kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: "caption"],
    ] }

    @discardableResult
    func write(
        _ name: String, type: String, frames: Int = 1, width: Int = 256, height: Int = 128,
        alpha: Bool = false, properties: [CFString: Any]? = Workspace.invented
    ) throws -> String {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type as CFString, frames, nil)!
        for frame in 0..<frames {
            CGImageDestinationAddImage(
                destination, image(width: width, height: height, alpha: alpha, seed: frame * 3),
                properties as CFDictionary?)
        }
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.storeFailure("fixture \(name) was not written")
        }
        try (data as Data).write(to: readFolder.appendingPathComponent(name))
        return input(name)
    }

    func run(_ tool: String, _ arguments: [String: Value]) async -> ToolOutput {
        await tools.handle(ToolCall(name: tool, arguments: namingItsSource(tool, arguments)))
    }

    func facts(_ path: String) -> (type: String?, count: Int, properties: [String: Any]) {
        let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
        return (
            CGImageSourceGetType(source) as String?, CGImageSourceGetCount(source),
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
        )
    }
}

@Suite("Image I/O on generated images", .serialized)
struct SystemImageStoreTests {

    @Test(
        "Every probed type converts, reads back as that type and is announced in the receipt",
        arguments: [
            ("public.jpeg", "jpg"), ("public.png", "png"), ("public.tiff", "tiff"),
            ("public.heic", "heic"), ("public.avif", "avif"), ("com.compuserve.gif", "gif"),
            ("com.microsoft.bmp", "bmp"), ("public.jpeg-2000", "jp2"),
            ("com.truevision.tga-image", "tga"), ("com.adobe.photoshop-image", "psd"),
        ])
    func convertMatrix(type: String, fileExtension: String) async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("source.png", type: "public.png")
        let target = workspace.output("converted.\(fileExtension)")
        let result = await workspace.run(
            "image_convert", ["path": .string(source), "output_path": .string(target), "type": .string(type)])
        #expect(!result.isError, "\(result.text)")
        let facts = workspace.facts(target)
        #expect(facts.type == type && facts.count == 1)
        #expect(facts.properties["PixelWidth"] as? Int == 256)
        #expect(result.text.contains("\"type\" : \"\(type)\""))
    }

    @Test("A file that exists is never replaced, and its bytes stay the same")
    func neverOverwrites() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("a.jpg", type: "public.jpeg")
        let target = workspace.output("b.png")
        let arguments: [String: Value] = ["path": .string(source), "output_path": .string(target), "type": "public.png"]
        #expect(!(await workspace.run("image_convert", arguments)).isError)
        let before = try Data(contentsOf: URL(fileURLWithPath: target))
        let again = await workspace.run("image_convert", arguments)
        #expect(again.isError && again.text.contains("already exists"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: target)) == before)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: workspace.writeFolder.path)
        #expect(leftovers.sorted() == ["b.png"])
    }

    @Test("Extracting one frame, shrinking and compositing alpha on a color")
    func convertOptions() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let animation = try workspace.write("anim.gif", type: "com.compuserve.gif", frames: 3, width: 64, height: 64, properties: nil)
        let frame = await workspace.run(
            "image_convert",
            ["path": .string(animation), "output_path": .string(workspace.output("frame.png")), "type": "public.png", "indexes": [1]])
        #expect(!frame.isError && workspace.facts(workspace.output("frame.png")).count == 1)
        let big = try workspace.write("big.jpg", type: "public.jpeg", width: 300, height: 200, properties: nil)
        let small = await workspace.run(
            "image_convert",
            ["path": .string(big), "output_path": .string(workspace.output("small.jpg")), "type": "public.jpeg", "ImageMaxPixelSize": 100])
        #expect(!small.isError)
        #expect(workspace.facts(workspace.output("small.jpg")).properties["PixelWidth"] as? Int == 100)
        let enlarged = await workspace.run(
            "image_convert",
            ["path": .string(big), "output_path": .string(workspace.output("huge.jpg")), "type": "public.jpeg", "ImageMaxPixelSize": 400])
        #expect(enlarged.isError && enlarged.text.contains("only shrinks"))
        let transparent = try workspace.write("alpha.png", type: "public.png", alpha: true, properties: nil)
        let flattened = await workspace.run(
            "image_convert",
            ["path": .string(transparent), "output_path": .string(workspace.output("flat.jpg")), "type": "public.jpeg", "BackgroundColor": "#FF0000"])
        #expect(!flattened.isError)
    }

    @Test("A type that cannot be written and a wrong extension are refused")
    func typeRules() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("a.png", type: "public.png")
        let webp = await workspace.run(
            "image_convert", ["path": .string(source), "output_path": .string(workspace.output("a.webp")), "type": "org.webmproject.webp"])
        #expect(webp.isError && webp.text.contains("not a type Image I/O writes"))
        let wrong = await workspace.run(
            "image_convert", ["path": .string(source), "output_path": .string(workspace.output("a.png")), "type": "public.jpeg"])
        #expect(wrong.isError && wrong.text.contains("does not end in an extension"))
        let text = try workspace.write("a.txt", type: "public.png")
        let notImage = await workspace.run("image_get_properties", ["path": .string(workspace.input("missing.png"))])
        #expect(notImage.isError && notImage.text.contains("Nothing exists"))
        try Data("not an image".utf8).write(to: URL(fileURLWithPath: workspace.input("fake.jpg")))
        let fake = await workspace.run("image_get_properties", ["path": .string(workspace.input("fake.jpg"))])
        #expect(fake.isError && fake.text.contains("could not be opened as an image"))
        _ = text
    }

    @Test(
        "Orientation is written without re-encoding for the types that copy, and refused for AVIF",
        arguments: [("public.jpeg", "jpg"), ("public.png", "png"), ("public.tiff", "tiff"), ("public.heic", "heic"), ("public.avif", "avif")])
    func orientation(type: String, fileExtension: String) async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("a.\(fileExtension)", type: type)
        let target = workspace.output("o.\(fileExtension)")
        let result = await workspace.run(
            "image_set_orientation", ["path": .string(source), "output_path": .string(target), "Orientation": 6])
        if type == "public.avif" {
            #expect(result.isError && result.text.contains("cannot rewrite the metadata"))
            #expect(!FileManager.default.fileExists(atPath: target))
        } else {
            #expect(!result.isError, "\(result.text)")
            #expect(workspace.facts(target).properties["Orientation"] as? Int == 6)
        }
    }

    @Test(
        "A capture date is written and found again",
        arguments: [("public.jpeg", "jpg"), ("public.png", "png"), ("public.tiff", "tiff"), ("public.heic", "heic")])
    func dateTime(type: String, fileExtension: String) async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("a.\(fileExtension)", type: type)
        for (name, date) in [("iso", "2021-05-06T07:08:09"), ("exif", "2021:05:06 07:08:09")] {
            let result = await workspace.run(
                "image_set_date_time",
                ["path": .string(source), "output_path": .string(workspace.output("\(name).\(fileExtension)")), "DateTime": .string(date)])
            #expect(!result.isError, "\(result.text)")
            #expect(result.text.contains("2021:05:06 07:08:09"))
        }
    }

    @Test("A tag value the listing clips is read whole through item")
    func longTagRead() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let jpeg = try workspace.write("a.jpg", type: "public.jpeg")
        let long = String(repeating: "A long invented note. ", count: 120)
        let written = await workspace.run(
            "image_set_metadata",
            [
                "path": .string(jpeg), "output_path": .string(workspace.output("long.jpg")),
                "namespaces": [["uri": "http://example.com/ns/", "prefix": "acme"]],
                "tags": [["path": "acme:note", "value": .string(long)]],
            ])
        #expect(!written.isError, "\(written.text)")
        let listing = await workspace.run("image_list_metadata_tags", ["path": .string(workspace.output("long.jpg")), "limit": 60])
        #expect(listing.text.contains("value is clipped to \(ToolCatalog.tagValueWidth) characters in each row"), "\(listing.text)")
        let rows = listing.text.components(separatedBy: "\"item\" : ").dropFirst().map { String($0.prefix { $0.isNumber }) }
        var whole = ""
        var noteItem = 0
        for row in rows {
            let item = await workspace.run("image_list_metadata_tags", ["path": .string(workspace.output("long.jpg")), "item": .int(Int(row)!)])
            if item.text.contains("acme:note") {
                whole = item.text
                noteItem = Int(row)!
            }
        }
        #expect(whole.contains(long), "the whole note was not returned")
        let window = await workspace.run("image_list_metadata_tags", ["path": .string(workspace.output("long.jpg")), "item": .int(noteItem), "max_characters": 50])
        #expect(window.text.hasPrefix("value: characters 1–50 of \(long.count). Pass character_offset=50 for the rest."), "\(window.text.prefix(200))")
    }

    @Test("Tags set on a JPEG are read back; a tag a PNG keeps is refused and nothing is written")
    func setMetadata() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let jpeg = try workspace.write("a.jpg", type: "public.jpeg")
        let good = await workspace.run(
            "image_set_metadata",
            [
                "path": .string(jpeg), "output_path": .string(workspace.output("m.jpg")),
                "namespaces": [["uri": "http://example.com/ns/", "prefix": "acme"]],
                "tags": [
                    ["path": "acme:ref", "value": "REF-000123"],
                    ["dictionaryName": "{GPS}", "propertyName": "Latitude", "value": 42.5],
                    ["path": "exif:UserComment", "value": "changed"],
                ],
            ])
        #expect(!good.isError, "\(good.text)")
        let tags = await workspace.run("image_list_metadata_tags", ["path": .string(workspace.output("m.jpg")), "limit": 60])
        #expect(tags.text.contains("acme:ref") && tags.text.contains("REF-000123"))
        let properties = workspace.facts(workspace.output("m.jpg")).properties
        #expect((properties["{GPS}"] as? [String: Any])?["Latitude"] as? Double == 42.5)

        let png = try workspace.write("a.png", type: "public.png")
        let kept = await workspace.run(
            "image_set_metadata",
            ["path": .string(png), "output_path": .string(workspace.output("m.png")), "tags": [["path": "exif:UserComment", "value": "changed"]]])
        #expect(kept.isError && kept.text.contains("nothing was written"))
        #expect(!FileManager.default.fileExists(atPath: workspace.output("m.png")))
        let unregistered = await workspace.run(
            "image_set_metadata",
            ["path": .string(jpeg), "output_path": .string(workspace.output("u.jpg")), "tags": [["path": "zzz:ref", "value": "x"]]])
        #expect(unregistered.isError)
    }

    @Test("Removal on a JPEG is verified by reading the result; PNG keeps XMP values and is refused")
    func removeMetadata() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let jpeg = try workspace.write("a.jpg", type: "public.jpeg")
        let result = await workspace.run(
            "image_remove_metadata",
            [
                "path": .string(jpeg), "output_path": .string(workspace.output("r.jpg")),
                "dictionaries": ["{GPS}", "{IPTC}", "{Exif}", "{TIFF}"], "ShouldExcludeGPS": true, "ShouldExcludeXMP": true,
            ])
        #expect(!result.isError, "\(result.text)")
        let properties = workspace.facts(workspace.output("r.jpg")).properties
        #expect(properties["{GPS}"] == nil && properties["{IPTC}"] == nil)
        #expect((properties["{Exif}"] as? [String: Any])?["UserComment"] == nil)
        #expect((properties["{TIFF}"] as? [String: Any])?["Artist"] == nil)

        let png = try workspace.write("a.png", type: "public.png")
        let refused = await workspace.run(
            "image_remove_metadata",
            ["path": .string(png), "output_path": .string(workspace.output("r.png")), "dictionaries": ["{IPTC}"]])
        #expect(refused.isError && refused.text.contains("still holds"))
        #expect(!FileManager.default.fileExists(atPath: workspace.output("r.png")))
        let gps = await workspace.run(
            "image_remove_metadata",
            ["path": .string(png), "output_path": .string(workspace.output("g.png")), "ShouldExcludeGPS": true])
        #expect(!gps.isError, "\(gps.text)")
        #expect(workspace.facts(workspace.output("g.png")).properties["{GPS}"] == nil)
    }

    private func locationLeft(in path: String) -> [String] {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else {
            return ["unreadable"]
        }
        var left: [String] = []
        for index in 0..<CGImageSourceGetCount(source) {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any] ?? [:]
            if let gps = properties["{GPS}"] as? [String: Any], !gps.isEmpty {
                left.append("image \(index) {GPS}: \(gps.keys.sorted().joined(separator: ","))")
            }
            if let metadata = CGImageSourceCopyMetadataAtIndex(source, index, nil) {
                for entry in CoreFoundationValue.tags(of: metadata) where entry.path.hasPrefix("exif:GPS") {
                    left.append("image \(index) tag \(entry.path)")
                }
            }
        }
        return left
    }

    @Test(
        "Removing location leaves none in the output, or fails and leaves no file, for every way of asking",
        arguments: ["public.jpeg", "public.png", "public.tiff", "public.heic", "public.avif"],
        [
            ["ShouldExcludeGPS": true],
            ["dictionaries": ["{GPS}"]],
            ["dictionaries": ["{GPS}", "{Exif}", "{TIFF}", "{IPTC}"], "ShouldExcludeGPS": true, "ShouldExcludeXMP": true],
        ] as [[String: Value]])
    func locationRemoval(type: String, request: [String: Value]) async throws {
        let fileExtension = try #require(UTType(type)?.preferredFilenameExtension)
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("located.\(fileExtension)", type: type)
        #expect(!locationLeft(in: source).isEmpty, "the fixture of \(type) holds no location to remove")
        let target = workspace.output("clean.\(fileExtension)")
        var arguments = request
        arguments["path"] = .string(source)
        arguments["output_path"] = .string(target)
        let result = await workspace.run("image_remove_metadata", arguments)
        let files = try FileManager.default.contentsOfDirectory(atPath: workspace.writeFolder.path)
        if result.isError {
            #expect(files.isEmpty, "\(type) failed but left \(files)")
        } else {
            #expect(files == ["clean.\(fileExtension)"], "\(files)")
            #expect(locationLeft(in: target).isEmpty, "\(type) kept \(locationLeft(in: target))")
        }
        #expect(!locationLeft(in: source).isEmpty)
    }

    @Test("Reading refuses a file that is not an image, a missing file, an index past the file and an output folder that does not exist")
    func readingRefusals() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let jpeg = try workspace.write("a.jpg", type: "public.jpeg")
        let text = workspace.input("not-an-image.jpg")
        try Data("plain text".utf8).write(to: URL(fileURLWithPath: text))
        for tool in ["image_get_properties", "image_view", "image_list_auxiliary_data", "image_list_metadata_tags"] {
            let refused = await workspace.run(tool, ["path": .string(text)])
            #expect(refused.isError && refused.text.contains("not an image"), "\(tool): \(refused.text)")
            let missing = await workspace.run(tool, ["path": .string(workspace.input("none.jpg"))])
            #expect(missing.isError, "\(tool)")
            let past = await workspace.run(tool, ["path": .string(jpeg), "index": 1])
            #expect(past.isError && past.text.contains("1 image"), "\(tool): \(past.text)")
        }
        let nowhere = await workspace.run(
            "image_convert",
            ["path": .string(jpeg), "output_path": .string(workspace.output("missing/a.png")), "type": "public.png"])
        #expect(nowhere.isError && nowhere.text.contains("does not exist"))
        #expect(!FileManager.default.fileExists(atPath: workspace.output("missing")))
    }

    @Test("XMP is exported with its tag count, read back as a sidecar, and a second export is refused")
    func exportXMP() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let jpeg = try workspace.write("a.jpg", type: "public.jpeg")
        let target = workspace.output("a.xmp")
        let result = await workspace.run("image_export_xmp", ["path": .string(jpeg), "output_path": .string(target)])
        #expect(!result.isError, "\(result.text)")
        let tags = await workspace.run("image_list_metadata_tags", ["path": .string(target), "limit": 60])
        #expect(!tags.isError && tags.text.contains("exif:GPSLatitude"), "\(tags.text)")
        let again = await workspace.run("image_export_xmp", ["path": .string(jpeg), "output_path": .string(target)])
        #expect(again.isError)
    }

    @Test(
        "Sequences keep their frame count; GIF, APNG and HEICS carry timing",
        arguments: [("com.compuserve.gif", "gif"), ("public.png", "png"), ("public.heics", "heics")])
    func sequences(type: String, fileExtension: String) async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let frames = try (0..<3).map { try workspace.write("f\($0).png", type: "public.png", properties: nil) }
        let target = workspace.output("s.\(fileExtension)")
        let result = await workspace.run(
            "image_create_sequence",
            ["paths": .array(frames.map { .string($0) }), "output_path": .string(target), "type": .string(type), "LoopCount": 2, "DelayTime": [0.5, 0.4, 0.3]])
        #expect(!result.isError, "\(result.text)")
        #expect(workspace.facts(target).count == 3)
        #expect(result.text.contains("0.5"))
    }

    @Test("A TIFF sequence takes no timing, and frames of different sizes are refused for APNG")
    func sequenceRules() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let first = try workspace.write("a.png", type: "public.png", properties: nil)
        let second = try workspace.write("b.png", type: "public.png", width: 100, height: 50, properties: nil)
        let tiff = await workspace.run(
            "image_create_sequence",
            ["paths": [.string(first), .string(second)], "output_path": .string(workspace.output("s.tiff")), "type": "public.tiff"])
        #expect(!tiff.isError && workspace.facts(workspace.output("s.tiff")).count == 2)
        let timed = await workspace.run(
            "image_create_sequence",
            ["paths": [.string(first), .string(second)], "output_path": .string(workspace.output("t.tiff")), "type": "public.tiff", "LoopCount": 1])
        #expect(timed.isError && timed.text.contains("timing applies"))
        let apng = await workspace.run(
            "image_create_sequence",
            ["paths": [.string(first), .string(second)], "output_path": .string(workspace.output("s.png")), "type": "public.png"])
        #expect(apng.isError)
        #expect(!FileManager.default.fileExists(atPath: workspace.output("s.png")))
    }

    @Test("A spatial photo holds two images in a stereo pair with the given intrinsics")
    func spatialPhoto() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let left = try workspace.write("l.png", type: "public.png", properties: nil)
        let right = try workspace.write("r.png", type: "public.png", properties: nil)
        let target = workspace.output("s.heic")
        let result = await workspace.run(
            "image_create_spatial_photo",
            [
                "left": .string(left), "right": .string(right), "output_path": .string(target),
                "baseline": 0.064, "Intrinsics": [200.5, 0, 128, 0, 200.5, 64, 0, 0, 1],
                "GroupImageDisparityAdjustment": 200,
            ])
        #expect(!result.isError, "\(result.text)")
        #expect(workspace.facts(target).count == 2)
        #expect(result.text.contains("StereoPair") && result.text.contains("\"GroupImageDisparityAdjustment\" : 200"))
        let small = try workspace.write("small.png", type: "public.png", width: 100, height: 50, properties: nil)
        let mismatch = await workspace.run(
            "image_create_spatial_photo",
            [
                "left": .string(left), "right": .string(small), "output_path": .string(workspace.output("m.heic")),
                "baseline": 0.064, "Intrinsics": [1, 0, 1, 0, 1, 1, 0, 0, 1], "GroupImageDisparityAdjustment": 0,
            ])
        #expect(mismatch.isError && mismatch.text.contains("same pixel size"))
    }

    @Test("A view is one image within the pixel and byte limits, PNG when it has transparency")
    func view() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let big = try workspace.write("big.jpg", type: "public.jpeg", width: 3000, height: 2000, properties: nil)
        let result = await workspace.run("image_view", ["path": .string(big)])
        #expect(!result.isError)
        let images = result.content.compactMap { block -> (String, Int)? in
            if case .image(let data, let mime) = block { return (mime, data.count) }
            return nil
        }
        #expect(images.count == 1 && images[0].0 == "image/jpeg")
        #expect(images[0].1 <= ToolCatalog.viewByteLimit * 4 / 3 + 4)
        #expect(result.text.contains("1568×1045"))
        let alpha = try workspace.write("alpha.png", type: "public.png", alpha: true, properties: nil)
        let transparent = await workspace.run("image_view", ["path": .string(alpha), "ThumbnailMaxPixelSize": 64])
        #expect(transparent.content.contains { if case .image(_, let mime) = $0 { mime == "image/png" } else { false } })
    }

    @Test("A thumbnail is generated from the image when asked")
    func thumbnail() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("a.jpg", type: "public.jpeg", width: 400, height: 200, properties: nil)
        let result = await workspace.run(
            "image_create_thumbnail",
            ["path": .string(source), "output_path": .string(workspace.output("t.png")), "type": "public.png", "ThumbnailMaxPixelSize": 50, "CreateThumbnailFromImageAlways": true])
        #expect(!result.isError, "\(result.text)")
        #expect(workspace.facts(workspace.output("t.png")).properties["PixelWidth"] as? Int == 50)
    }

    @Test("Properties, tags and auxiliary data are read from a file that carries them")
    func reading() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let width = 64, height = 32
        var samples = [Float32](repeating: 0.5, count: width * height)
        for index in samples.indices { samples[index] = Float32(index % 64) / 64 }
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, workspace.image(width: 256, height: 128), Workspace.invented as CFDictionary)
        CGImageDestinationAddAuxiliaryDataInfo(
            destination, kCGImageAuxiliaryDataTypeDisparity,
            [
                kCGImageAuxiliaryDataInfoData: Data(bytes: samples, count: samples.count * 4),
                kCGImageAuxiliaryDataInfoDataDescription: [
                    kCGImagePropertyWidth: width, kCGImagePropertyHeight: height,
                    kCGImagePropertyBytesPerRow: width * 4, kCGImagePropertyPixelFormat: 1_717_856_627,
                ],
            ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let path = workspace.input("depth.jpg")
        try (data as Data).write(to: URL(fileURLWithPath: path))

        let auxiliary = await workspace.run("image_list_auxiliary_data", ["path": .string(path)])
        #expect(auxiliary.text.contains("kCGImageAuxiliaryDataTypeDisparity") && auxiliary.text.contains("\"byteCount\" : \(samples.count * 4)"))
        let properties = await workspace.run("image_get_properties", ["path": .string(path), "max_characters": 16_000])
        #expect(properties.text.contains("\"{GPS}\"") && properties.text.contains("\"PixelWidth\" : 256"))
        let tags = await workspace.run("image_list_metadata_tags", ["path": .string(path), "limit": 60])
        #expect(tags.text.contains("exif:GPSLatitude"))
        let animated = try workspace.write("anim.gif", type: "com.compuserve.gif", frames: 3, width: 32, height: 32, properties: nil)
        let frames = await workspace.run("image_get_properties", ["path": .string(animated), "index": 2])
        #expect(frames.text.contains("This file holds 3 images; image 2 is shown."))
        let past = await workspace.run("image_get_properties", ["path": .string(animated), "index": 3])
        #expect(past.isError && past.text.contains("index=3 does not exist"))
    }

    @Test("A small image is not enlarged by a large size, in a view or a thumbnail")
    func noEnlargement() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let icon = try workspace.write("icon.png", type: "public.png", width: 100, height: 100, properties: nil)
        let view = await workspace.run("image_view", ["path": .string(icon)])
        #expect(view.text.contains("100×100 pixels shown of 100×100"))
        let thumbnail = await workspace.run(
            "image_create_thumbnail",
            ["path": .string(icon), "output_path": .string(workspace.output("t.png")), "type": "public.png", "ThumbnailMaxPixelSize": 16_384, "CreateThumbnailFromImageAlways": true])
        #expect(!thumbnail.isError)
        #expect(workspace.facts(workspace.output("t.png")).properties["PixelWidth"] as? Int == 100)
    }

    @Test("A link at the output is never replaced and nothing is created behind it")
    func danglingLinkAtTheOutput() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let secret = FileManager.default.temporaryDirectory.appendingPathComponent("apple-image-mcp-secret-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: secret, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: secret) }
        let source = try workspace.write("a.png", type: "public.png")
        let dangling = workspace.writeFolder.appendingPathComponent("dangling.jpg")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: secret.appendingPathComponent("never.jpg"))
        let overLink = await workspace.run(
            "image_convert", ["path": .string(source), "output_path": .string(dangling.path), "type": "public.jpeg"])
        #expect(overLink.isError)
        #expect(!FileManager.default.fileExists(atPath: secret.appendingPathComponent("never.jpg").path))
    }

    @Test("A file the account cannot read is a permission error of the file, not of macOS")
    func unreadableFile() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let source = try workspace.write("locked.png", type: "public.png")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: source)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: source) }
        let result = await workspace.run("image_get_properties", ["path": .string(source)])
        #expect(result.isError && result.failure == "ToolError.filePermissionRefused")
        #expect(result.text.contains("own permissions") && !result.text.contains("System Settings → Privacy"))
    }
}
