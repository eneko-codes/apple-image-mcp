# CLAUDE.md

Guidance for Claude Code (claude.ai/code) when working in this repository.

## Data rule

Tests and checks use images generated in a temporary folder or a folder made for the purpose, with invented properties (`ACME`, `user`, `REF-000123`). Never open the owner's real photographs, never point the server at the Photos library or a real folder to try a tool, and delete what a check created. A live check of the signed binary uses invented images in a folder of its own under `~/Code`.

## What this is

A local MCP server (Swift 6, stdio transport, macOS 27 or later) over Image I/O: `CGImageSource`, `CGImageDestination`, `CGImageMetadata` and the property constants. No network, no Apple events, **no third-party dependency**: `Package.swift` lists none, and the MCP protocol (JSON-RPC over stdio) is `MCPServer.swift` over Foundation.

`MCPServer.swift`, `Value.swift`, `ToolStandard.swift`, `UserHome.swift`, `scripts/check-sandbox.sh` and the tests `MCPProtocolTests.swift`, `ToolStandardTests.swift` and `UserHomeTests.swift` are identical in every one of the owner's MCP servers (the tests differ only in their `@testable import`). A change to one is made to every copy in the same piece of work.

## Native surface

Used: type identifiers, source properties and metadata, thumbnails, auxiliary data info, destinations with `AddImageFromSource`, `AddImage`, `SetProperties`, `CopyImageSource`, `CGImageMetadata` tags and namespaces, XMP packets.

Not used: `CGAnimateImage*`, incremental sources, raw depth, matte and gain-map samples, `CGImageSourceSetAllowableTypes` and `kCGImageSourceAllowableTypes`, `kCGImageSourcePrioritizeQuality` (27.0), `CGImageDestinationAddAuxiliaryDataInfo`, GPU texture keys. Image I/O has no crop, rotation, filter or RAW development API, so none is offered.

## Architecture

`Sources/ImageMCPCore` holds everything; `Sources/apple-image-mcp/main.swift` is a launcher, because a test target cannot import an executable target.

- The folders are the sandbox's: `Folders` names the five, `FolderTests` holds them to the entitlements, and no code limits a path. `PathScope` only canonicalises and opens a source to tell which refusal it was (`EPERM` is macOS, `EACCES` the file's own mode). `ScopedPath` and `WriteScopedPath` have `fileprivate` initialisers, so a store method cannot be reached with an unchecked path, and a source cannot stand where an output is required. `PathScope` also follows Finder aliases with `FinderAlias`, before canonicalising, in every source and in the parent folders of an `output_path`; an alias at the output name is never followed.
- The objects of a call are the `path`, `left`, `right`, `paths` and `output_path` it names, found in the arguments by `ImageTools.files`, by file name and path, so a tool cannot leave one out.
- `SystemImageStore` is the only code that calls Image I/O. `ImageStore` is the seam the tests fake.
- A write encodes to memory, reads the result back to check it, writes a temporary file beside the target and moves it with `renamex_np(RENAME_EXCL)`, so an existing file is never replaced. `CGImageDestinationCreateWithURL` overwrites and is not used.
- `CopyImageSource` needs the same type in and out and is documented as unsupported for some formats; do not call `Finalize` after it. Orientation and DateTime are exclusive with Metadata.
- `image_remove_metadata` judges what remains against an encode of the bare pixels, because Image I/O regenerates structural keys (`PixelXDimension`, `ColorSpace`) it cannot drop. Orientation is kept.
- Sizes, ranges and the time limit are constants in `ToolCatalog`, and schemas quote them by interpolation. `Arguments.int`, `optionalQuantity` and `optionalRatio` move a quantity into its range and collect the notice; identifiers and enumerations are refused. `Arguments.requireOnly` refuses an argument the schema does not list, also inside `tags` and `namespaces`.
- `image_list_metadata_tags` clips a value and a qualifier list to `tagValueWidth` and `tagQualifierWidth` in a page; every row carries an `item` number, and `item` with `field`, `character_offset` and `max_characters` returns that one tag whole in windows. `item` is refused together with `limit` or `offset`.
- `image_view` shrinks by a quarter until the encoded image is within `viewByteLimit`; the base64 form stays under 1.5 MB.
- `BoundsTests` holds every notice, bound and length.

## Names

Paging and file arguments are snake_case. Image I/O options are Apple's constant name without the `kCGImage` prefix and group word. Results use the keys Image I/O returns.

## Commands

```bash
swift build
swift test
./scripts/pack.sh
```

HEIC and AVIF encoding needs the system's image services: run `swift test` outside a restricted shell.

## Packaging

`extension/manifest.json`, `Resources/Info.plist` and `ImageMCPServer.version` carry the version and must agree; `VersionTests` checks them. The manifest `tools` list must match `ToolCatalog`. The icon is the server's own: `Resources/icon.icon` rendered by Icon Composer's `ictool` to `Resources/icon.png` at 512 pixels. Apple silicon only: `pack.sh` refuses any other architecture. Releases carry source only; never attach or publish a signed binary.

## Diagnostics

Logs go to stderr through `Diagnostics`. stdout is the JSON-RPC stream: never `print`. Log a fixed event, the tool name, the error's kind and a duration; never an argument, a path or a result. The per-call log is `CallLog`.
