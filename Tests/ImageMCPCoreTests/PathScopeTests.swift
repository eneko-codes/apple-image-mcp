import Foundation
import Testing

@testable import ImageMCPCore

@Suite("Path scope")
struct PathScopeTests {

    private final class RefusingStore: FakeImageStore, @unchecked Sendable {
        let state: FolderState
        init(_ state: FolderState) { self.state = state }
        override func probe(_ path: String) -> FolderState { state }
    }

    @Test("A path resolves to its canonical form")
    func resolves() throws {
        let store = FakeImageStore()
        store.resolutions = ["/Users/user/Pictures/link": "/Users/user/Documents"]
        let scope = PathScope(store: store)
        #expect(try scope.resolve("/Users/user/Pictures/a.jpg").path == "/Users/user/Pictures/a.jpg")
        #expect(try scope.resolve("/Users/user/Pictures/link/b.jpg").path == "/Users/user/Documents/b.jpg")
    }

    @Test("A refusal by macOS, by the file's mode and a missing file are told apart")
    func refusals() {
        #expect(throws: ToolError.macOSRefused(path: "/Users/user/Pictures/a.jpg", writing: false)) {
            try PathScope(store: RefusingStore(.macOSRefused)).resolve("/Users/user/Pictures/a.jpg")
        }
        #expect(throws: ToolError.filePermissionRefused(path: "/Users/user/Pictures/a.jpg", writing: false)) {
            try PathScope(store: RefusingStore(.modeRefused)).resolve("/Users/user/Pictures/a.jpg")
        }
        #expect(throws: ToolError.notFound(path: "/Users/user/Pictures/a.jpg")) {
            try PathScope(store: RefusingStore(.missing)).resolve("/Users/user/Pictures/a.jpg")
        }
    }

    @Test("An output that is a source is refused, ignoring case")
    func outputIsSource() throws {
        let scope = PathScope(store: FakeImageStore())
        let source = try scope.resolve("/Users/user/Pictures/A.jpg")
        let output = try scope.resolveForWrite("/Users/user/Pictures/a.JPG")
        #expect(throws: ToolError.self) { try scope.requireDistinct(output, from: [source]) }
    }
}
