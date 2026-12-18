import Foundation
import Testing

@testable import ImageMCPCore

@Suite("Bounds")
struct BoundsTests {

    @Test("Instructions and every description stay within the longest allowed text")
    func lengths() {
        #expect(ImageMCPServer.instructions.utf16.count <= ToolStandard.longestDescription)
        #expect(
            ToolStandard.overlongTexts(
                instructions: ImageMCPServer.instructions, catalog: ToolCatalog.all()
            ).isEmpty)
    }

    @Test("Stated bounds in the texts are the constants the code enforces")
    func statedBounds() {
        let view = ToolCatalog.view.description ?? ""
        #expect(view.contains("\(ToolCatalog.viewByteLimit) bytes"))
        #expect(ImageMCPServer.instructions.contains("\(ToolCatalog.viewPixelSizeRange.upperBound) pixels"))
        #expect(ImageMCPServer.instructions.contains("\(Int(ToolCatalog.callTimeout.components.seconds)) seconds"))
        #expect((ToolCatalog.createSpatialPhoto.description ?? "").contains("baseline metres"))
        #expect((ToolCatalog.removeMetadata.description ?? "").isEmpty == false)
        #expect((ToolCatalog.getProperties.description ?? "").contains("\(ToolCatalog.defaultMaxCharacters) characters"))
    }

    @Test("The type listing pages from the second row on and says where it ends")
    func typePaging() async {
        let store = FakeImageStore()
        store.types = (0..<12).map {
            ImageTypeIdentifier(identifier: "type.\($0)", isReadable: true, isWritable: $0 % 2 == 0)
        }
        let tools = scopedTools(store)
        let first = await call(tools, "image_list_type_identifiers", ["limit": 5])
        #expect(first.text.hasPrefix("Showing 1–5 of 12 type identifiers. Pass offset=5 for the next page."))
        let second = await call(tools, "image_list_type_identifiers", ["limit": 5, "offset": 5])
        #expect(second.text.contains("Showing 6–10 of 12") && second.text.contains("type.5"))
        #expect(!second.text.contains("type.4\""))
        let last = await call(tools, "image_list_type_identifiers", ["limit": 5, "offset": 10])
        #expect(last.text.contains("Showing 11–12 of 12 type identifiers. That is all."))
        let moved = await call(tools, "image_list_type_identifiers", ["limit": 0, "offset": -3])
        #expect(moved.text.contains("limit=0 is outside 1–200; 1 was used."))
        #expect(moved.text.contains("offset=-3 is outside 0–10000000; 0 was used."))
    }

    @Test("Tags are paged, long values are clipped and the clipping is announced")
    func tagPaging() async {
        let store = FakeImageStore()
        store.tags = (0..<40).map {
            ImageTag(
                path: "x:t\($0)", namespace: "http://example.com/", prefix: "x", name: "t\($0)",
                type: "string", value: .string(String(repeating: "v", count: $0 == 3 ? 500 : 5)),
                qualifiers: [])
        }
        let tools = scopedTools(store)
        let page = await call(tools, "image_list_metadata_tags", ["path": "/Users/user/Pictures/a.jpg", "limit": 10])
        #expect(page.text.contains("Showing 1–10 of 40 tags. Pass offset=10 for the next page."))
        #expect(page.text.contains("value is clipped to \(ToolCatalog.tagValueWidth) characters in each row. Read one in full with image_list_metadata_tags with item="))
        #expect(page.text.contains("\"item\" : 4") && page.text.contains("\"item\" : 10"))
        let past = await call(tools, "image_list_metadata_tags", ["path": "/Users/user/Pictures/a.jpg", "offset": 40])
        #expect(past.text.contains("offset=40 is past the end. That is all."))
    }

    @Test("One clipped tag is read whole through item, in windows that follow one another")
    func wholeTag() async {
        let store = FakeImageStore()
        store.tags = (0..<3).map {
            ImageTag(
                path: "x:t\($0)", namespace: "http://example.com/", prefix: "x", name: "t\($0)",
                type: "string", value: .string(String(repeating: "v", count: 25_000)),
                qualifiers: [.string(String(repeating: "q", count: 300))])
        }
        let tools = scopedTools(store)
        let path: Value = "/Users/user/Pictures/a.jpg"
        let first = await call(tools, "image_list_metadata_tags", ["path": path, "item": 2])
        #expect(first.text.hasPrefix("value: characters 1–\(ToolCatalog.defaultMaxCharacters) of 25000. Pass character_offset=\(ToolCatalog.defaultMaxCharacters) for the rest."))
        #expect(first.text.contains("tag 2 of 3:") && first.text.contains("x:t1"))
        let last = await call(tools, "image_list_metadata_tags", ["path": path, "item": 2, "character_offset": .int(ToolCatalog.defaultMaxCharacters), "max_characters": 16_000])
        #expect(last.text.hasPrefix("value: characters 10001–25000 of 25000. That is all."))
        let qualifiers = await call(tools, "image_list_metadata_tags", ["path": path, "item": 1, "field": "qualifiers"])
        #expect(qualifiers.text.contains(String(repeating: "q", count: 300)) && !qualifiers.text.contains("characters 1–"))
        #expect(first.text.utf16.count < ToolStandard.longestResult)
    }

    @Test("item is refused past the listing or with limit or offset, and its companions need it")
    func wholeTagRefusals() async {
        let store = FakeImageStore()
        store.tags = [ImageTag(path: "x:t", namespace: nil, prefix: nil, name: nil, type: "string", value: .string("v"), qualifiers: [])]
        let tools = scopedTools(store)
        let path: Value = "/Users/user/Pictures/a.jpg"
        #expect(await call(tools, "image_list_metadata_tags", ["path": path, "item": 2]).text.contains("the listing holds 1 tags"))
        #expect(await call(tools, "image_list_metadata_tags", ["path": path, "item": 0]).isError)
        #expect(await call(tools, "image_list_metadata_tags", ["path": path, "item": 1, "limit": 5]).text.contains("does not apply together with item"))
        #expect(await call(tools, "image_list_metadata_tags", ["path": path, "item": 1, "offset": 1]).isError)
        #expect(await call(tools, "image_list_metadata_tags", ["path": path, "item": 1, "field": "path"]).isError)
        for name in ["field", "character_offset", "max_characters"] {
            let argument: Value = name == "field" ? "value" : 5
            #expect(await call(tools, "image_list_metadata_tags", ["path": path, name: argument]).text.contains("needs item"), "\(name)")
        }
        let moved = await call(tools, "image_list_metadata_tags", ["path": path, "item": 1, "max_characters": 1_000_000])
        #expect(moved.text.contains("max_characters=1000000 is outside 1–\(ToolCatalog.maxCharactersRange.upperBound)"))
    }

    @Test("The properties text is read through a window that continues where the last ended")
    func propertyWindow() async {
        let tools = scopedTools()
        let first = await call(tools, "image_get_properties", ["path": "/Users/user/Pictures/a.jpg", "max_characters": 50])
        #expect(first.text.hasPrefix("Characters 1–50 of "))
        #expect(first.text.contains("Pass character_offset=50 for the rest."))
        let second = await call(
            tools, "image_get_properties",
            ["path": "/Users/user/Pictures/a.jpg", "max_characters": 50, "character_offset": 50])
        #expect(second.text.hasPrefix("Characters 51–100 of "))
    }

    @Test("The longest result is cut with the standard notice and never exceeds the limit")
    func guardCuts() {
        let long = String(repeating: "x\n", count: ToolStandard.longestResult)
        let output = ToolOutput(text: long, objects: []).withinTheStandard()
        #expect(output.text.utf16.count <= ToolStandard.longestResult)
        #expect(output.text.hasPrefix("Cut at \(ToolStandard.longestResult) of "))
    }

    @Test("A status result names the folders and the limits")
    func status() async {
        let result = await call(scopedTools(), "image_status", [:])
        #expect(result.text.contains("Folders:") && result.text.contains("~/Downloads"))
        #expect(result.text.contains("\(ToolCatalog.viewByteLimit) bytes"))
    }

    @Test("Tag limits are moved at both ends and a page of the largest rows fits the longest result")
    func tagLimits() async {
        let store = FakeImageStore()
        store.tags = (0..<200).map { _ in
            ImageTag(
                path: String(repeating: "p", count: 80), namespace: String(repeating: "n", count: 80),
                prefix: "x", name: String(repeating: "m", count: 80), type: "string",
                value: .string(String(repeating: "v", count: 900)),
                qualifiers: [.string(String(repeating: "q", count: 900))])
        }
        let tools = scopedTools(store)
        let path: Value = "/Users/user/Pictures/a.jpg"
        let low = await call(tools, "image_list_metadata_tags", ["path": path, "limit": 0])
        #expect(low.text.contains("limit=0 is outside 1–60; 1 was used."))
        let high = await call(tools, "image_list_metadata_tags", ["path": path, "limit": 61])
        #expect(high.text.contains("limit=61 is outside 1–60; 60 was used."))
        #expect(high.text.utf16.count <= ToolStandard.longestResult)
        #expect(high.text.contains("Pass offset="))
    }

    @Test("Window sizes are moved at both ends and an offset past the end says so")
    func windowLimits() async {
        let tools = scopedTools()
        let path: Value = "/Users/user/Pictures/a.jpg"
        let zero = await call(tools, "image_get_properties", ["path": path, "max_characters": 0])
        #expect(zero.text.contains("max_characters=0 is outside 1–16000; 1 was used."))
        let big = await call(tools, "image_get_properties", ["path": path, "max_characters": 16_001])
        #expect(big.text.contains("max_characters=16001 is outside 1–16000; 16000 was used."))
        let past = await call(tools, "image_get_properties", ["path": path, "character_offset": 100_000])
        #expect(past.text.contains("character_offset=100000 is past the end. That is all."))
    }

    @Test("Delay times are moved into their range with a notice naming the entry")
    func delayClamp() async {
        let store = FakeImageStore()
        let tools = scopedTools(store)
        let result = await call(
            tools, "image_create_sequence",
            [
                "paths": ["/Users/user/Pictures/1.png", "/Users/user/Pictures/2.png"],
                "output_path": "/Users/user/Output/s.gif", "type": "com.compuserve.gif",
                "DelayTime": [-1, 5000],
            ])
        #expect(result.text.contains("DelayTime[0]=-1.0 is outside 0.0–3600.0; 0.0 was used."))
        #expect(result.text.contains("DelayTime[1]=5000.0 is outside 0.0–3600.0; 3600.0 was used."))
        #expect(store.lastSequence?.request.delayTimes == [0, 3600])
    }

    @Test("The baseline is accepted up to its constant and refused above it or at zero")
    func baselineBounds() async {
        let tools = scopedTools()
        var arguments: [String: Value] = [
            "left": "/Users/user/Pictures/l.png", "right": "/Users/user/Pictures/r.png",
            "output_path": "/Users/user/Output/s.heic", "baseline": 10,
            "Intrinsics": [1, 0, 1, 0, 1, 1, 0, 0, 1], "GroupImageDisparityAdjustment": 0,
        ]
        #expect(!(await call(tools, "image_create_spatial_photo", arguments)).isError)
        arguments["baseline"] = 10.5
        #expect(await call(tools, "image_create_spatial_photo", arguments).isError)
        arguments["baseline"] = 0
        #expect(await call(tools, "image_create_spatial_photo", arguments).isError)
    }

    @Test("A receipt with more images than it lists says where the rest is")
    func receiptCut() async {
        let store = FakeImageStore()
        store.receiptImages = ToolCatalog.receiptImageLimit + 5
        store.receiptDetails = ["notes": .string(String(repeating: "d", count: ToolCatalog.receiptDetailWidth + 10))]
        let result = await call(
            scopedTools(store), "image_convert",
            ["path": "/Users/user/Pictures/a.png", "output_path": "/Users/user/Output/a.jpg", "type": "public.jpeg"])
        #expect(result.text.contains("The receipt lists images 1–\(ToolCatalog.receiptImageLimit) of \(ToolCatalog.receiptImageLimit + 5). Read the others with image_get_properties"))
        #expect(result.text.contains("notes is clipped to \(ToolCatalog.receiptDetailWidth) characters in each row. Read one in full with image_get_properties on the receipt's path. The longest here holds \(ToolCatalog.receiptDetailWidth + 10) characters."))
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
    }

    @Test("A dictionary list above its count or with a name above its length is refused")
    func dictionaryBounds() async {
        let tools = scopedTools()
        let base: [String: Value] = ["path": "/Users/user/Pictures/a.jpg", "output_path": "/Users/user/Output/b.jpg"]
        var many = base
        many["dictionaries"] = .array((0..<51).map { .string("{D\($0)}") })
        #expect(await call(tools, "image_remove_metadata", many).isError)
        var long = base
        long["dictionaries"] = [.string("{" + String(repeating: "x", count: 40) + "}")]
        #expect(await call(tools, "image_remove_metadata", long).isError)
        var fine = base
        fine["dictionaries"] = [.string("{" + String(repeating: "x", count: 38) + "}")]
        #expect(!(await call(tools, "image_remove_metadata", fine)).isError)
    }
}
