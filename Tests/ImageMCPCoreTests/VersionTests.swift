import Foundation
import Testing

@testable import ImageMCPCore

@Suite("Version")
struct VersionTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test("The manifest, the Info.plist and the server report one version")
    func agree() throws {
        let manifest = try JSONSerialization.jsonObject(
            with: Data(contentsOf: Self.root.appendingPathComponent("extension/manifest.json")))
            as? [String: Any]
        let plist = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: Self.root.appendingPathComponent("Resources/Info.plist")),
            format: nil) as? [String: Any]
        #expect(manifest?["version"] as? String == ImageMCPServer.version)
        #expect(plist?["CFBundleShortVersionString"] as? String == ImageMCPServer.version)
        #expect(plist?["CFBundleIdentifier"] as? String == "codes.eneko.apple-image-mcp")
    }

    @Test("The manifest lists exactly the tools the server has")
    func manifestTools() throws {
        let manifest = try JSONSerialization.jsonObject(
            with: Data(contentsOf: Self.root.appendingPathComponent("extension/manifest.json")))
            as? [String: Any]
        let listed = (manifest?["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        #expect(Set(listed ?? []) == Set(ToolCatalog.all().map(\.name)))
    }
}
