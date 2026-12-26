import Foundation

public enum ToolError: Error, Equatable {
    case outputIsSource(path: String)
    case outputExists(path: String)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case notFound(path: String)
    case aliasNotFollowed(FinderAlias.Problem)
    case notAnImage(path: String)
    case imageIndexOutOfRange(argument: String, index: Int, imageCount: Int)
    case typeNotWritable(type: String, writableCount: Int)
    case typeNotCopyable(type: String, detail: String)
    case extensionMismatch(output: String, type: String, extensions: [String])
    case notApplied(items: [String])
    case nameMismatch(expected: String, present: String)
    case remains(items: [String])
    case macOSRefused(path: String, writing: Bool)
    case filePermissionRefused(path: String, writing: Bool)
    case storeFailure(String)
    case unknownTool(String)
    case unknownArguments([String], allowed: [String], in: String? = nil)
    case timedOut(seconds: Int, writes: Bool)

    public var message: String {
        switch self {
        case .outputIsSource(let path):
            return """
                output_path '\(ToolStandard.echo(path))' is a file this tool reads. Every tool \
                that writes makes a new file and leaves its source as it was: choose another \
                output_path.
                """

        case .outputExists(let path):
            return """
                A file already exists at '\(ToolStandard.echo(path))'. No tool here overwrites \
                a file: choose an output_path that does not exist yet.
                """

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(ToolStandard.echo(name))' is not valid: \(reason)"

        case .notFound(let path):
            return "Nothing exists at '\(ToolStandard.echo(path))'."

        case .aliasNotFollowed(let problem):
            return problem.localizedDescription

        case .notAnImage(let path):
            return """
                '\(ToolStandard.echo(path))' could not be opened as an image by Image I/O. \
                It is probably not an image whatever its extension says, a type this Mac \
                cannot read, or truncated. image_list_type_identifiers lists what this Mac reads.
                """

        case .imageIndexOutOfRange(let argument, let index, let imageCount):
            return """
                \(argument)=\(index) does not exist: this file holds \(imageCount) \
                image\(imageCount == 1 ? "" : "s"), numbered from 0.
                """

        case .typeNotWritable(let type, let writableCount):
            return """
                '\(ToolStandard.echo(type))' is not a type Image I/O writes on this Mac. \
                image_list_type_identifiers lists the \(writableCount) it writes; many types \
                that it reads, such as WebP, JPEG XL and camera RAW, cannot be written.
                """

        case .typeNotCopyable(let type, let detail):
            return """
                Image I/O cannot rewrite the metadata of a '\(ToolStandard.echo(type))' file \
                without re-encoding it: \(ToolStandard.echo(detail)) Only JPEG, PNG, TIFF, PSD and HEIC \
                are copied this way. \
                image_convert writes a re-encoded copy with the metadata options it takes; \
                image_remove_metadata re-encodes while removing.
                """

        case .extensionMismatch(let output, let type, let extensions):
            let accepted = extensions.isEmpty ? "none declared" : extensions.joined(separator: ", ")
            return """
                output_path '\(ToolStandard.echo(output))' does not end in an extension of \
                '\(ToolStandard.echo(type))' (\(accepted)). Name the file with one of them so \
                that it opens as what it is.
                """

        case .nameMismatch(let expected, let present):
            return """
                expected_name is '\(ToolStandard.echo(expected))' but the file at path is named \
                '\(ToolStandard.echo(present))'. Nothing was changed: check path, or pass the name the file has.
                """

        case .notApplied(let items):
            return """
                Image I/O accepted the call but the result does not hold what was asked, so \
                nothing was written: \(Self.itemList(items))

                That format or file did not take the change through this route.
                """

        case .remains(let items):
            return """
                The re-encoded file still holds what was to be removed, so nothing was \
                written: \(Self.itemList(items))
                """

        case .macOSRefused(let path, let writing):
            return Self.macOSRefusal(path: path, writing: writing)

        case .filePermissionRefused(let path, let writing):
            return Self.filePermissionRefusal(path: path, writing: writing)

        case .storeFailure(let detail):
            return "Image I/O returned an error: \(ToolStandard.echo(detail))"

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .unknownArguments(let unknown, let allowed, let context):
            let names = unknown.prefix(Self.listedCandidates).map { "'\(ToolStandard.echo($0))'" }
                .joined(separator: ", ")
            let more =
                unknown.count > Self.listedCandidates
                ? " and \(unknown.count - Self.listedCandidates) more" : ""
            let place = context.map { " in \($0)" } ?? ""
            let accepted = allowed.isEmpty ? "none" : allowed.joined(separator: ", ")
            return "Not an argument\(place): \(names)\(more). It accepts: \(accepted)."

        case .timedOut(let seconds, let writes):
            let consequence =
                writes
                ? "The file may still have been written: look at output_path before trying again."
                : "This call only reads, so nothing was changed."
            return """
                The call did not finish within \(seconds) seconds and was abandoned. \
                \(consequence)

                Ask for less: a smaller image, fewer indexes or fewer files.
                """
        }
    }

    static let listedCandidates = 5

    static func macOSRefusal(path: String, writing: Bool, home: String = UserHome.path) -> String {
        let folders = Folders.reachable(home: home)
        let reach = "The App Sandbox, which macOS enforces, decides what this server can reach: it can \(Folders.summary(folders))."
        guard let folder = Folders.containing(path, in: folders) else {
            let advice = writing ? "Give an output_path inside ~/Downloads." : "Copy the file into one of those folders and pass its new path."
            return "macOS refused access to '\(ToolStandard.echo(path))': it is outside the folders this server can reach. \(reach) \(advice)"
        }
        if writing && !folder.canCreateFiles {
            return """
                macOS refused access to '\(ToolStandard.echo(path))': it is inside \(Folders.shortName(folder)), which this server \
                can only read. \(reach) Give an output_path inside ~/Downloads.
                """
        }
        guard folder.isProtectedByPrivacy else {
            return """
                macOS refused access to '\(ToolStandard.echo(path))' although it is inside \(Folders.shortName(folder)), which the \
                sandbox allows. The file or its folder may carry a system flag such as Locked in Finder's Get Info, or an access \
                control entry that denies this server.
                """
        }
        return """
            macOS refused access to '\(ToolStandard.echo(path))' although it is inside \(Folders.shortName(folder)), which the \
            sandbox allows. That is macOS's privacy permission, not the file's own permissions: open System Settings → Privacy & \
            Security → Files & Folders → apple-image-mcp and turn on \(folder.name). It takes effect at once.
            """
    }

    static func filePermissionRefusal(path: String, writing: Bool) -> String {
        let doing = writing ? "create a file in its folder" : "read it"
        return """
            The file's own permissions do not let this account \(doing): '\(ToolStandard.echo(path))'. macOS reported an ordinary \
            permission error, not a sandbox or privacy refusal, so System Settings is not the fix. Change the permissions of \
            the \(writing ? "folder" : "file"), for example in Finder's Get Info → Sharing & Permissions.
            """
    }

    private static func itemList(_ items: [String]) -> String {
        let shown = items.prefix(listedCandidates).map { ToolStandard.echo($0) }
        let more = items.count > listedCandidates ? " and \(items.count - listedCandidates) more" : ""
        return shown.joined(separator: "; ") + more
    }
}
