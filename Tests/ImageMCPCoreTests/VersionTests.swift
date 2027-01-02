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
}
