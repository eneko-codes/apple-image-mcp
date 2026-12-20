import Foundation
import Testing

@testable import ImageMCPCore

private let pictures = "/Users/user/Pictures"
private let output = "/Users/user/Output"

@Suite("Dispatch")
struct DispatchTests {

    @Test("An unknown tool and an unlisted argument are refused before the store is touched")
    func refusals() async {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        let unknown = await call(tools, "image_nope", [:])
        #expect(unknown.isError)
        let extra = await call(
            tools, "image_get_properties", ["path": "\(pictures)/a.jpg", "format": "png"])
        #expect(extra.isError && extra.text.contains("Not an argument") && extra.text.contains("'format'"))
        #expect(!store.touched)
    }

    @Test("image_status names the folders and takes no argument")
    func status() async {
        let tools = scopedTools()
        let status = await call(tools, "image_status", [:])
        #expect(!status.isError && status.objects.isEmpty)
        #expect(status.text.hasPrefix("Image scope: this server can read ~/Desktop, ~/Documents, ~/Code, ~/Pictures and ~/Downloads, and create new files only in ~/Downloads"))
        #expect(status.text.contains("— read only, macOS asks for no permission"))
        #expect(status.text.contains("— read and create new files, macOS asks for permission on first use"))
        #expect(status.text.contains("Files & Folders → apple-image-mcp"))
        let refused = await call(tools, "image_status", ["limit": 5])
        #expect(refused.isError)
    }

    @Test("A write tool refuses an output that is one of its sources before the store is touched")
    func writeScope() async {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        let same = await call(
            tools, "image_set_orientation",
            ["path": "\(pictures)/a.jpg", "output_path": "\(pictures)/a.jpg", "Orientation": 6])
        #expect(same.isError && same.text.contains("is a file this tool reads"))
        #expect(!store.touched)
    }

    @Test("A result and a failure both name the files of the call")
    func objects() async {
        let tools = scopedTools()
        let done = await call(
            tools, "image_set_orientation",
            ["path": "\(pictures)/a.jpg", "output_path": "\(output)/a-turned.jpg", "Orientation": 6])
        #expect(done.objects == [
            TouchedObject(name: "a-turned.jpg", identifier: "\(output)/a-turned.jpg"),
            TouchedObject(name: "a.jpg", identifier: "\(pictures)/a.jpg"),
        ])
        let sequence = await call(
            tools, "image_create_sequence",
            ["paths": ["\(pictures)/one.png", "~/Code/two.png"], "output_path": "\(output)/anim.gif", "type": "com.compuserve.gif"])
        #expect(Set(sequence.objects.map(\.name)) == ["one.png", "two.png", "anim.gif"])
        let failed = await call(tools, "image_set_orientation", ["path": "\(pictures)/a.jpg", "output_path": "\(output)/b.jpg", "Orientation": 9])
        #expect(failed.isError && failed.failure == "ToolError.badArgument")
        #expect(failed.objects.map(\.name) == ["b.jpg", "a.jpg"])
    }

    @Test("image_convert passes every option through and moves a quality outside 0–1")
    func convert() async throws {
        let store = FakeImageStore()
        let result = await call(
            scopedTools(store), "image_convert",
            [
                "path": "\(pictures)/a.png", "output_path": "\(output)/a.jpg",
                "type": "public.jpeg", "indexes": [0, 2], "LossyCompressionQuality": 3,
                "ImageMaxPixelSize": 64, "BackgroundColor": "#112233", "EmbedThumbnail": true,
                "PreserveGainMap": true, "EncodeRequest": "ToISOGainmap",
                "PNGInterlaceType": 1, "PNGCompressionFilter": 8, "TGACompression": 1,
                "TIFFCompression": 5, "JFIFIsProgressive": true,
            ])
        #expect(!result.isError)
        #expect(result.text.contains("LossyCompressionQuality=3.0 is outside 0.0–1.0; 1.0 was used."))
        let request = try #require(store.lastConvert)
        #expect(request.type == "public.jpeg" && request.indexes == [0, 2])
        #expect(request.lossyCompressionQuality == 1 && request.imageMaxPixelSize == 64)
        #expect(request.backgroundColor == "#112233" && request.encodeRequest == .toISOGainmap)
        #expect(request.pngInterlaceType == 1 && request.pngCompressionFilter == 8)
        #expect(request.tgaCompression == 1 && request.tiffCompression == 5)
        #expect(request.embedThumbnail == true && request.preserveGainMap == true)
        #expect(request.jfifIsProgressive == true)
    }

    @Test("Values that are not allowed are refused, not moved")
    func enumerations() async {
        let tools = scopedTools()
        let base: [String: Value] = [
            "path": "\(pictures)/a.png", "output_path": "\(output)/a.tiff", "type": "public.tiff",
        ]
        for (name, value) in [
            ("TIFFCompression", Value.int(6)), ("EncodeRequest", "ToHDR"),
            ("BackgroundColor", "red"), ("PNGInterlaceType", 2), ("indexes", [-1]),
        ] as [(String, Value)] {
            var arguments = base
            arguments[name] = value
            let result = await call(tools, "image_convert", arguments)
            #expect(result.isError, "\(name) should be refused")
        }
    }

    @Test("image_view clamps the size, defaults the transform to true and returns an image block")
    func view() async throws {
        let store = FakeImageStore()
        let result = await call(
            scopedTools(store), "image_view",
            ["path": "\(pictures)/a.jpg", "ThumbnailMaxPixelSize": 5000, "DecodeRequest": "ToSDR"])
        #expect(result.text.contains("ThumbnailMaxPixelSize=5000 is outside 1–1568; 1568 was used."))
        #expect(store.lastView?.maxPixelSize == 1568 && store.lastView?.transform == true)
        #expect(store.lastView?.decode == .toSDR)
        #expect(result.content.contains { if case .image = $0 { true } else { false } })
    }

    @Test("image_set_metadata reads both tag forms and refuses a mixed or a bad one")
    func setMetadata() async throws {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        let base: [String: Value] = ["path": "\(pictures)/a.jpg", "output_path": "\(output)/b.jpg"]
        var good = base
        good["tags"] = [
            ["path": "dc:creator", "value": ["a", "b"]],
            ["dictionaryName": "{TIFF}", "propertyName": "Artist", "value": "user"],
            ["path": "exif:UserComment", "value": nil],
        ]
        good["namespaces"] = [["uri": "http://example.com/ns/", "prefix": "acme"]]
        let accepted = await call(tools, "image_set_metadata", good)
        #expect(!accepted.isError)
        #expect(store.lastChanges.count == 3)
        #expect(store.lastNamespaces == [MetadataNamespace(uri: "http://example.com/ns/", prefix: "acme")])
        for tag: Value in [
            ["path": "x:y", "dictionaryName": "{TIFF}", "propertyName": "Artist", "value": "v"],
            ["path": "x:y"], ["path": "x:y", "value": ["k": "v"]], ["dictionaryName": "{TIFF}", "value": "v"],
            ["path": "x:y", "value": "v", "extra": 1],
        ] {
            var bad = base
            bad["tags"] = [tag]
            let result = await call(tools, "image_set_metadata", bad)
            #expect(result.isError)
        }
    }

    @Test("image_set_orientation and image_set_date_time validate before writing")
    func orientationAndDate() async {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        let base: [String: Value] = ["path": "\(pictures)/a.jpg", "output_path": "\(output)/b.jpg"]
        for orientation in [0, 9] {
            var arguments = base
            arguments["Orientation"] = .int(orientation)
            let result = await call(tools, "image_set_orientation", arguments)
            #expect(result.isError)
        }
        for date in ["2021-02-30T01:02:03", "2021-05-06", "2021-05-06T07:08:09Z", "2021:05:06T07:08:09", "2021-13-01T00:00:00"] {
            var arguments = base
            arguments["DateTime"] = .string(date)
            let result = await call(tools, "image_set_date_time", arguments)
            #expect(result.isError, "\(date) should be refused")
        }
        #expect(store.lastOrientation == nil && store.lastDateTime == nil)
        var good = base
        good["DateTime"] = "2021:05:06 07:08:09"
        let result = await call(tools, "image_set_date_time", good)
        #expect(!result.isError && store.lastDateTime == "2021:05:06 07:08:09")
    }

    @Test("image_remove_metadata refuses a name that does not match the file and writes nothing")
    func removeMetadataNameMismatch() async {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        let arguments: [String: Value] = [
            "path": "\(pictures)/a.jpg", "output_path": "\(output)/b.jpg", "expected_name": "other.jpg",
            "dictionaries": ["{GPS}"],
        ]
        let wrong = await call(tools, "image_remove_metadata", arguments)
        #expect(wrong.isError && wrong.text.contains("other.jpg") && wrong.text.contains("a.jpg"))
        #expect(store.lastRemoval == nil)
        var missing = arguments
        missing["expected_name"] = nil
        let absent = await tools.handle(ToolCall(name: "image_remove_metadata", arguments: missing))
        #expect(absent.isError && absent.text.contains("expected_name"))
    }

    @Test("image_remove_metadata needs something to remove and only names in braces")
    func removeMetadata() async throws {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        let base: [String: Value] = ["path": "\(pictures)/a.jpg", "output_path": "\(output)/b.jpg"]
        let nothing = await call(tools, "image_remove_metadata", base)
        #expect(nothing.isError)
        var bad = base
        bad["dictionaries"] = ["Exif"]
        #expect(await call(tools, "image_remove_metadata", bad).isError)
        var good = base
        good["dictionaries"] = ["{Exif}", "{GPS}"]
        good["ShouldExcludeXMP"] = true
        #expect(!(await call(tools, "image_remove_metadata", good)).isError)
        let request = try #require(store.lastRemoval)
        #expect(request.dictionaries == ["{Exif}", "{GPS}"] && request.excludeXMP && !request.excludeGPS)
    }

    @Test("image_export_xmp and image_create_spatial_photo check the output extension")
    func extensions() async {
        let tools = scopedTools()
        let export = await call(
            tools, "image_export_xmp", ["path": "\(pictures)/a.jpg", "output_path": "\(output)/a.txt"])
        #expect(export.isError && export.text.contains(".xmp"))
        let spatial = await call(
            tools, "image_create_spatial_photo",
            [
                "left": "\(pictures)/l.png", "right": "\(pictures)/r.png",
                "output_path": "\(output)/s.jpg", "baseline": 0.064,
                "Intrinsics": [1, 0, 1, 0, 1, 1, 0, 0, 1], "GroupImageDisparityAdjustment": 0,
            ])
        #expect(spatial.isError && spatial.text.contains(".heic"))
    }

    @Test("image_create_spatial_photo passes the intrinsics untouched and checks their count")
    func spatial() async throws {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        var arguments: [String: Value] = [
            "left": "\(pictures)/l.png", "right": "\(pictures)/r.png",
            "output_path": "\(output)/s.heic", "baseline": 0.064,
            "Intrinsics": [200.5, 0, 128, 0, 200.5, 64, 0, 0, 1],
            "GroupImageDisparityAdjustment": 20_000,
        ]
        let result = await call(tools, "image_create_spatial_photo", arguments)
        #expect(!result.isError)
        #expect(result.text.contains("GroupImageDisparityAdjustment=20000 is outside -10000–10000; 10000 was used."))
        let request = try #require(store.lastSpatial)
        #expect(request.intrinsics == [200.5, 0, 128, 0, 200.5, 64, 0, 0, 1])
        #expect(request.disparityAdjustment == 10_000 && request.baselineMeters == 0.064)
        arguments["Intrinsics"] = [1, 2, 3]
        #expect(await call(tools, "image_create_spatial_photo", arguments).isError)
        arguments["Intrinsics"] = [200.5, 0, 128, 0, 200.5, 64, 0, 0, 1]
        arguments["baseline"] = 0
        #expect(await call(tools, "image_create_spatial_photo", arguments).isError)
    }

    @Test("image_create_sequence needs one delay per path and refuses an output that is a source")
    func sequence() async throws {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        var arguments: [String: Value] = [
            "paths": ["\(pictures)/1.png", "\(pictures)/2.png"], "output_path": "\(output)/s.gif",
            "type": "com.compuserve.gif", "LoopCount": 0, "DelayTime": [0.5, 0.2],
        ]
        #expect(!(await call(tools, "image_create_sequence", arguments)).isError)
        #expect(store.lastSequence?.request.delayTimes == [0.5, 0.2])
        #expect(store.lastSequence?.frames.count == 2)
        arguments["DelayTime"] = [0.5]
        #expect(await call(tools, "image_create_sequence", arguments).isError)
        arguments["DelayTime"] = [0.5, 0.2]
        arguments["output_path"] = "\(pictures)/2.png"
        let overSource = await call(tools, "image_create_sequence", arguments)
        #expect(overSource.isError && overSource.text.contains("is a file this tool reads"))
    }

    @Test("image_create_thumbnail requires the size and accepts only 2, 4 or 8 to subsample")
    func thumbnail() async throws {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        var arguments: [String: Value] = [
            "path": "\(pictures)/a.jpg", "output_path": "\(output)/t.jpg", "type": "public.jpeg",
        ]
        #expect(await call(tools, "image_create_thumbnail", arguments).isError)
        arguments["ThumbnailMaxPixelSize"] = 64
        arguments["SubsampleFactor"] = 3
        #expect(await call(tools, "image_create_thumbnail", arguments).isError)
        arguments["SubsampleFactor"] = 4
        arguments["CreateThumbnailFromImageAlways"] = true
        #expect(!(await call(tools, "image_create_thumbnail", arguments)).isError)
        #expect(store.lastThumbnail?.subsampleFactor == 4 && store.lastThumbnail?.fromImageAlways == true)
        #expect(store.lastThumbnail?.withTransform == false)
    }

    @Test("A call that outlasts its time limit is abandoned with the words for a write")
    func timeout() async {
        final class Held: ImageStoreWrapper, @unchecked Sendable {
            let release = DispatchSemaphore(value: 0)
            override func convert(_ path: ScopedPath, request: ConvertRequest, to output: WriteScopedPath) throws -> ImageReceipt {
                release.wait()
                return try super.convert(path, request: request, to: output)
            }
        }
        let store = Held()
        let tools = ImageTools(store: store, timeout: .milliseconds(200), log: { _ in })
        let result = await call(
            tools, "image_convert",
            ["path": "\(pictures)/a.png", "output_path": "\(output)/a.jpg", "type": "public.jpeg"])
        store.release.signal()
        #expect(result.isError && result.text.contains("may still have been written"))
    }
}

class ImageStoreWrapper: FakeImageStore, @unchecked Sendable {}
