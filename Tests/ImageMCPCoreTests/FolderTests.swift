import Foundation
import Testing

@testable import ImageMCPCore

@Suite("What the repository's files grant and say")
struct FolderTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func property(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The entitlements hold the sandbox, Pictures read-only, Downloads read and write, three read-only folders and the log folder")
    func entitlements() throws {
        let entitlements = try property("Resources/entitlements.plist")
        #expect(
            Set(entitlements.keys) == [
                "com.apple.security.app-sandbox",
                "com.apple.security.assets.pictures.read-only",
                "com.apple.security.files.downloads.read-write",
                "com.apple.security.temporary-exception.files.home-relative-path.read-only",
                "com.apple.security.temporary-exception.files.home-relative-path.read-write",
            ])
        #expect(entitlements["com.apple.security.assets.pictures.read-only"] as? Bool == true)
        #expect(entitlements["com.apple.security.files.downloads.read-write"] as? Bool == true)
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String]
                == ["/Desktop/", "/Documents/", "/Code/"])
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
    }

    @Test("The folders the status tool names are the ones the entitlements grant")
    func entitlementsMatchStatus() throws {
        let entitlements = try property("Resources/entitlements.plist")
        let readOnly = try #require(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String])
        let named = Folders.reachable(home: "").filter { !$0.canCreateFiles }.map { $0.path + "/" }
        #expect(Set(readOnly + ["/Pictures/"]) == Set(named))
        #expect(Folders.reachable(home: "").filter(\.canCreateFiles).map(\.name) == ["Downloads"])
    }

    @Test("Info.plist asks for Desktop, Documents and Downloads and for no volume")
    func usageDescriptions() throws {
        let info = try property("Resources/Info.plist")
        let keys = info.keys.filter { $0.hasSuffix("UsageDescription") }
        #expect(
            Set(keys) == ["NSDesktopFolderUsageDescription", "NSDocumentsFolderUsageDescription", "NSDownloadsFolderUsageDescription"])
        #expect((info["NSDesktopFolderUsageDescription"] as? String)?.contains("create") == false)
        #expect((info["NSDownloadsFolderUsageDescription"] as? String)?.contains("create") == true)
    }

    @Test("The manifest has no folder setting and passes the program no arguments")
    func manifestHasNoFolderSettings() throws {
        let data = try Data(contentsOf: Self.root.appending(path: "extension/manifest.json"))
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["user_config"] == nil)
        let server = try #require(manifest["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect(configuration["args"] == nil)
    }

    @Test("Nothing in the code, scripts or texts names a folder list or a root")
    func noRoots() throws {
        let enumerator = FileManager.default.enumerator(at: Self.root.appending(path: "Sources"), includingPropertiesForKeys: nil)
        let code = (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        let texts = ["README.md", "CLAUDE.md", "extension/manifest.json", "scripts/pack.sh"].map { Self.root.appending(path: $0) }
        for file in code + texts {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["read_roots", "write_roots", "readRoots", "writeRoots", "--read-roots", "Folders Claude may"] {
                #expect(!text.contains(word), "\(file.lastPathComponent): \(word)")
            }
        }
    }

    @Test("A call names the files in its path arguments by file name and path")
    func objectsOfACall() {
        let arguments: [String: Value] = [
            "path": "/Users/user/Documents/photo.jpg", "output_path": "~/Downloads/photo-small.jpg",
            "paths": ["/Users/user/Code/one.png", "/Users/user/Code/one.png", "~/Pictures/two.png"],
            "type": "public.jpeg",
        ]
        let objects = ImageTools.files(in: arguments)
        #expect(objects.map(\.name).sorted() == ["one.png", "photo-small.jpg", "photo.jpg", "two.png"])
        #expect(objects.contains(TouchedObject(name: "photo.jpg", identifier: "/Users/user/Documents/photo.jpg")))
        #expect(objects.contains(TouchedObject(name: "photo-small.jpg", identifier: UserHome.path + "/Downloads/photo-small.jpg")))
    }

    @Test("A failure names the file it was about")
    func failureNamesItsFile() async throws {
        let workspace = try Workspace()
        defer { workspace.cleanUp() }
        let missing = workspace.input("absent.png")
        let failed = await workspace.run("image_get_properties", ["path": .string(missing)])
        #expect(failed.isError)
        #expect(failed.objects.map(\.name) == ["absent.png"])
        #expect(failed.failure == "ToolError.notFound")
    }

    @Test("A refusal by the sandbox is told from one by the file's own mode")
    func refusalKinds() {
        let sandbox = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)),
        ])
        let mode = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)),
        ])
        #expect(SystemImageStore.refusal(of: sandbox, path: "/p", writing: true) == .macOSRefused(path: "/p", writing: true))
        #expect(SystemImageStore.refusal(of: mode, path: "/p", writing: true) == .filePermissionRefused(path: "/p", writing: true))
        #expect(SystemImageStore.refusal(of: NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError), path: "/p", writing: false) == nil)
    }

    @Test("A refusal says which folder, and which of the two causes")
    func refusalTexts() {
        let home = "/Users/user"
        let outside = ToolError.macOSRefusal(path: "/etc/hosts", writing: false, home: home)
        #expect(outside.contains("outside the folders this server can reach") && outside.contains("~/Pictures"))
        let readOnly = ToolError.macOSRefusal(path: "/Users/user/Desktop/new.jpg", writing: true, home: home)
        #expect(readOnly.contains("~/Desktop, which this server can only read") && readOnly.contains("inside ~/Downloads"))
        let privacy = ToolError.macOSRefusal(path: "/Users/user/Downloads/a.jpg", writing: false, home: home)
        #expect(privacy.contains("Files & Folders → apple-image-mcp and turn on Downloads"))
        let unprotected = ToolError.macOSRefusal(path: "/Users/user/Pictures/a.jpg", writing: false, home: home)
        #expect(!unprotected.contains("System Settings"))
    }
}
