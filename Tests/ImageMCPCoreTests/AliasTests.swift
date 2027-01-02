import Foundation
import Testing

@testable import ImageMCPCore

@Suite("Finder aliases through the tools", .serialized)
struct AliasTests {

    private func alias(_ name: String, of original: String, in workspace: Workspace) throws -> String {
        let data = try URL(fileURLWithPath: original).bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: URL(fileURLWithPath: workspace.input(name)))
        return workspace.input(name)
    }

    @Test("An image given as an alias is read, and the result says which original")
    func followsAnAlias() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let original = try workspace.write("original.png", type: "public.png")
        let shortcut = try alias("shortcut.png", of: original, in: workspace)
        for tool in ["image_get_properties", "image_view"] {
            let result = await workspace.run(tool, ["path": .string(shortcut)])
            #expect(!result.isError, "\(result.text)")
            #expect(result.text.contains("is a Finder alias of") && result.text.contains("original.png"))
        }
    }

    @Test("An original that is gone or unreadable fails the call and is never named")
    func refusesWithoutNaming() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let original = try workspace.write("original.png", type: "public.png")
        let shortcut = try alias("shortcut.png", of: original, in: workspace)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: original)
        let unreadable = await workspace.run("image_get_properties", ["path": .string(shortcut)])
        #expect(unreadable.isError && unreadable.text.contains("this server cannot read"))
        #expect(!unreadable.text.contains("original.png"))
        try FileManager.default.removeItem(atPath: original)
        let gone = await workspace.run("image_get_properties", ["path": .string(shortcut)])
        #expect(gone.isError && gone.text.contains("original cannot be found"))
        #expect(!gone.text.contains("original.png"))
    }

    @Test("Nothing is written through an alias that stands at the output name")
    func outputAlias() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let original = try workspace.write("original.png", type: "public.png")
        let source = try workspace.write("source.png", type: "public.png")
        let shortcut = try alias("shortcut.png", of: original, in: workspace)
        let before = try Data(contentsOf: URL(fileURLWithPath: original))
        let result = await workspace.run(
            "image_convert", ["path": .string(source), "output_path": .string(shortcut), "type": "public.png"])
        #expect(result.isError && result.text.contains("already exists"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: original)) == before)
    }
}
