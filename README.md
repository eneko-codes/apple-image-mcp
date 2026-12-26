<p align="center">
  <img src="Resources/icon.png" width="128" height="128" alt="apple-image-mcp icon: two mountains and a sun">
</p>

# apple-image-mcp

A local MCP server, written in Swift on Apple's Image I/O, that lets Claude look inside and work with your image files: read properties and metadata, view, convert, make thumbnails, edit metadata, build animated sequences and spatial photos. It ships as a Claude extension, and each of its 15 tools is a permission switch in Claude.

No network. No Finder. No Apple events. Image I/O only, with no third-party library. Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | Effect | What it does |
|---|---|---|
| `image_status` | read | Reports the folders this server reads, the one it creates files in, and the program's path. Opens no folder. |
| `image_list_type_identifiers` | read | Lists the type identifiers Image I/O reads and writes on this Mac, one page at a time. |
| `image_get_properties` | read | Reads the property dictionaries of one image file (Exif, GPS, TIFF, IPTC, maker, DNG, animation timing, groups) through a window of text. |
| `image_list_metadata_tags` | read | Lists the XMP-style metadata tags of one image or of an .xmp sidecar, one page at a time. A value or qualifier list that a page clips is read whole with `item`. |
| `image_view` | read | Decodes one image and returns it scaled to at most 1568 pixels and 1 MB. |
| `image_list_auxiliary_data` | read | Lists the depth, disparity, matte and gain-map data one image carries, with descriptions and sizes. |
| `image_convert` | create | Re-encodes the chosen images of a file into a new file of another type, with Image I/O's destination options. |
| `image_create_thumbnail` | create | Makes a thumbnail of one image and writes it as a new file. |
| `image_set_metadata` | create | Writes metadata tags into a new copy of an image without re-encoding, and reads the result back to check them. |
| `image_set_orientation` | create | Writes the orientation tag into a new copy of an image without re-encoding; pixels are not rotated. |
| `image_set_date_time` | create | Writes a capture date into a new copy of an image without re-encoding. |
| `image_remove_metadata` | create | Re-encodes an image into a new copy with chosen metadata removed, and fails if any of it remains. It takes `expected_name`, the file name of the source, and writes nothing when it differs. |
| `image_export_xmp` | create | Writes the metadata of one image as a new .xmp sidecar file. |
| `image_create_sequence` | create | Writes several images as the frames of one new GIF, animated PNG, HEICS or multi-image file. |
| `image_create_spatial_photo` | create | Packages a left and a right image as one stereo HEIC spatial photo with the camera intrinsics given. |

Image I/O options keep Apple's constant names without their `kCGImage` prefix and group word (`LossyCompressionQuality`, `ThumbnailMaxPixelSize`, `ShouldExcludeGPS`), and properties come back under Apple's own keys (`{Exif}`, `PixelWidth`). `index` is zero-based and defaults to the primary image.

## Behaviour worth knowing

- Every tool that writes makes a new file at a path you choose inside `~/Downloads`. An existing file is never replaced: the file is written beside the target and moved into place only if the name is still free.
- Every writing tool reads its result back and refuses, writing nothing, when what was asked is not there. Image I/O often accepts a metadata call and keeps the old value (PNG, TIFF, PSD and HEIC keep tags they already hold), and the check is what tells.
- `image_set_metadata`, `image_set_orientation` and `image_set_date_time` copy the image without re-encoding (`CGImageDestinationCopyImageSource`); this works for JPEG, PNG, TIFF, PSD and HEIC and is refused for AVIF, GIF, JPEG 2000, BMP, OpenEXR and PDF.
- `image_remove_metadata` re-encodes (`CGImageDestinationAddImageFromSource`), so a lossy type such as JPEG may change its pixels, and auxiliary data is not carried. It compares the result with an encode of the bare pixels and fails if a requested dictionary still holds anything more. PNG and PSD keep IPTC and TIFF values stored in XMP, so asking for those is refused there. GPS exclusion cannot filter location data in a maker note or custom XMP.
- Image I/O reads about 60 types and writes 22. WebP, JPEG XL and camera RAW are read-only.
- Image I/O has no crop, rotation, filters or free width by height resize; `ImageMaxPixelSize` only shrinks, inside a square.
- `image_create_spatial_photo` takes the camera intrinsics as given and computes nothing from a field of view; the right camera sits `baseline` metres along +x.

## What it can reach

The server runs inside the macOS App Sandbox, and the sandbox, not the server's own code, decides which files it can reach. It has no setting for folders.

A Finder alias given as an image or a folder is followed to its original, and the result says so. An original that is gone or that the server cannot read fails the call. An alias that already stands at `output_path` is never followed, so nothing is written through it. When `path` is an alias, the `expected_name` of `image_remove_metadata` is the original's file name.

- It can read `~/Desktop`, `~/Documents`, `~/Downloads`, `~/Pictures` and `~/Code`.
- It creates new files only in `~/Downloads`, through the standard entitlement `com.apple.security.files.downloads.read-write`. `~/Pictures` is read through `com.apple.security.assets.pictures.read-only`; Desktop, Documents and Code are read-only home-relative exceptions.
- It never overwrites or deletes a file, and never changes its source.
- It has no network entitlement and sends no Apple event.

The permission macOS asks for is the Files & Folders one, the first time a call reaches `~/Desktop`, `~/Documents` or `~/Downloads`. `~/Pictures` and `~/Code` are not protected by macOS and ask for nothing. If the answer was no, turn the folder on under System Settings → Privacy & Security → Files & Folders → `apple-image-mcp` (add the server with + first if it is not listed); it takes effect at once. Before macOS 27.3 that list cannot be edited, and the only way is Full Disk Access, which is the whole disk.

An error says which of two things refused a path. A refusal by macOS (the sandbox or the privacy permission) names the folders above and says what to do. An ordinary permission error (the file's own mode) says so, and System Settings is not the fix. `image_status` opens no folder, so it never shows a permission dialog, and the server shows none at launch either.

## Log

Every call is logged to `~/Library/Logs/codes.eneko.mcp/apple-image-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, its effect, the kind of object, the file name and path of each file named in the call (names cut to 60 characters), how many there were, the outcome, the kind of error and the duration. It never holds metadata, pixels or the value of any other argument.

## Install

An Apple silicon Mac on macOS 27 or later, and Xcode 27 (Swift 6) to build.

```bash
./scripts/pack.sh
open -a Claude dist/apple-image-mcp.mcpb
```

`scripts/pack.sh` builds for arm64, signs with the entitlements in `Resources/entitlements.plist` and the identity in `MCPB_SIGN_IDENTITY` (ad hoc without it, which macOS asks about again after every rebuild), checks the App Sandbox and the tools, and writes `dist/apple-image-mcp.mcpb`. The icon is drawn for this server with Icon Composer: `Resources/icon.icon` is the source and `Resources/icon.png` its render.

## Known limits

Run against the packed server, signed with the Developer ID, with invented images in a folder under `~/Code` and one under `~/Pictures`: reading in both, the refusal of a write into either with the folder named, an unknown argument and a missing file. `com.apple.security.assets.pictures.read-only` was seen working. Not run: a read or a write in `~/Desktop`, `~/Documents` or `~/Downloads`, so the macOS permission dialog, the refusal of a denied folder and `com.apple.security.files.downloads.read-write` were not seen working.

Not exercised, because the fixtures were small generated images and no camera files:

- Location removal was proven on JPEG, PNG, TIFF, HEIC and AVIF files drawn for the purpose (location dictionary and tags gone, or the call fails and writes nothing); camera files with location in a maker note or custom XMP are not covered, as Image I/O does not filter them.
- Camera files, maker notes, multi-image camera HEIC and RAW decoding.
- Animated AVIF, and the `EncodeRequest` values `ToSDR` and `ToISOHDR` (only `ToISOGainmap` was run, on HEIC).
- Auxiliary data other than disparity.

## Development

```bash
swift build
swift test
```

The tests use images generated in a temporary folder and nothing else; `FolderTests` holds the entitlements, the usage descriptions and the manifest to what this README says. HEIC and AVIF encoding needs the system's image services, so run `swift test` outside a restricted shell.

## Licence

MIT
