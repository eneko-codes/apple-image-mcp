import Foundation

public struct ImageTools: ToolHandler {
    private let store: any ImageStore
    private let scope: PathScope
    private let format: Format
    private let timeout: Duration
    private let log: @Sendable (String) -> Void

    public init(
        store: any ImageStore, timeout: Duration = ToolCatalog.callTimeout,
        log: (@Sendable (String) -> Void)? = nil
    ) {
        self.store = store
        self.format = Format()
        self.scope = PathScope(store: store)
        self.timeout = timeout
        self.log = log ?? { Diagnostics.write($0) }
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let objects = Self.files(in: parameters.arguments)
        let trail = FinderAlias.Trail()
        let outcome = await FinderAlias.$trail.withValue(trail) {
            await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                await Deadline.run(within: timeout) {
                    do {
                        return Result<ToolOutput, any Error>.success(try run(parameters))
                    } catch {
                        return .failure(error)
                    }
                }
            }
        }
        switch outcome {
        case .success(var output)?:
            output.objects = objects
            output.count = objects.count
            return Self.saying(trail.notices, in: output)
        case .failure(let error)?:
            return Self.saying(
                trail.notices, in: failure(error, tool: parameters.name, since: started, objects: objects))
        case nil:
            let writes =
                ToolCatalog.all().first { $0.name == parameters.name }?.annotations.readOnlyHint
                != true
            return Self.saying(
                trail.notices,
                in: failure(
                    ToolError.timedOut(seconds: Int(timeout.components.seconds), writes: writes),
                    tool: parameters.name, since: started, objects: objects))
        }
    }

    private static func saying(_ notices: [String], in output: ToolOutput) -> ToolOutput {
        guard case .text(let text)? = output.content.first else { return output }
        var said = output
        said.content[0] = .text(ToolStandard.withNotices(notices, text))
        return said
    }

    static let pathArguments: Set<String> = ["path", "output_path", "left", "right"]

    static func files(in arguments: [String: Value]?) -> [TouchedObject] {
        var found: [TouchedObject] = []
        func add(_ text: String) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let path = URL(fileURLWithPath: UserHome.expandingTilde(in: trimmed)).standardizedFileURL.path
            found.append(TouchedObject(name: URL(fileURLWithPath: path).lastPathComponent, identifier: path))
        }
        for (name, value) in (arguments ?? [:]).sorted(by: { $0.key < $1.key }) {
            if pathArguments.contains(name), let text = value.stringValue { add(text) }
            if name == "paths", case .array(let items) = value {
                for item in items { if let text = item.stringValue { add(text) } }
            }
        }
        var seen: Set<String> = []
        return found.filter { seen.insert($0.identifier ?? $0.name).inserted }
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant, objects: [TouchedObject]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started, to: log)
        let reported = error as? ToolError ?? ToolError.storeFailure((error as NSError).localizedDescription)
        return ToolOutput(failure: Diagnostics.kind(of: reported), text: reported.message, objects: objects)
    }

    private func run(_ parameters: ToolCall) throws -> ToolOutput {
        guard ToolCatalog.all().contains(where: { $0.name == parameters.name }) else {
            throw ToolError.unknownTool(parameters.name)
        }
        let arguments = Arguments(parameters.arguments)
        try arguments.requireOnly(ToolCatalog.argumentNames(of: parameters.name))

        switch parameters.name {
        case ToolCatalog.statusName: return text(status())
        case ToolCatalog.listTypeIdentifiersName: return text(try listTypeIdentifiers(arguments))
        case ToolCatalog.getPropertiesName: return text(try getProperties(arguments))
        case ToolCatalog.listMetadataTagsName: return text(try listMetadataTags(arguments))
        case ToolCatalog.viewName: return try view(arguments)
        case ToolCatalog.listAuxiliaryDataName: return text(try listAuxiliaryData(arguments))
        case ToolCatalog.convertName: return text(try convert(arguments))
        case ToolCatalog.createThumbnailName: return text(try createThumbnail(arguments))
        case ToolCatalog.setMetadataName: return text(try setMetadata(arguments))
        case ToolCatalog.setOrientationName: return text(try setOrientation(arguments))
        case ToolCatalog.setDateTimeName: return text(try setDateTime(arguments))
        case ToolCatalog.removeMetadataName: return text(try removeMetadata(arguments))
        case ToolCatalog.exportXMPName: return text(try exportXMP(arguments))
        case ToolCatalog.createSequenceName: return text(try createSequence(arguments))
        case ToolCatalog.createSpatialPhotoName: return text(try createSpatialPhoto(arguments))
        default: throw ToolError.unknownTool(parameters.name)
        }
    }

    private func text(_ value: String) -> ToolOutput {
        ToolOutput(text: value, objects: [])
    }

    private func status() -> String {
        let types = store.typeIdentifiers()
        return format.status(
            binaryPath: Self.binaryPath, readableTypes: types.filter(\.isReadable).count,
            writableTypes: types.filter(\.isWritable).count)
    }

    static var binaryPath: String {
        CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            ?? "apple-image-mcp"
    }

    private func readPath(_ arguments: Arguments, _ name: String = "path") throws -> ScopedPath {
        try scope.resolve(try arguments.requiredString(name))
    }

    private func writePath(_ arguments: Arguments, sources: [ScopedPath]) throws
        -> WriteScopedPath
    {
        let output = try scope.resolveForWrite(try arguments.requiredString("output_path"))
        try scope.requireDistinct(output, from: sources)
        return output
    }

    private func index(_ arguments: Arguments) throws -> Int? {
        try arguments.optionalIdentifier("index", in: ToolCatalog.imageIndexRange)
    }

    private func listTypeIdentifiers(_ arguments: Arguments) throws -> String {
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultTypeLimit, limits: ToolCatalog.typeLimitRange)
        return format.types(
            store.typeIdentifiers(), limit: page.limit, offset: page.offset,
            notices: arguments.notices)
    }

    private func getProperties(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let imageIndex = try index(arguments)
        let characterOffset = try arguments.int(
            "character_offset", default: 0, in: ToolCatalog.offsetRange)
        let maxCharacters = try arguments.int(
            "max_characters", default: ToolCatalog.defaultMaxCharacters,
            in: ToolCatalog.maxCharactersRange)
        let properties = try store.properties(path, index: imageIndex)
        return format.properties(
            properties, characterOffset: characterOffset, maxCharacters: maxCharacters,
            notices: arguments.notices)
    }

    private func listMetadataTags(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let imageIndex = try index(arguments)
        let rootPath = try arguments.optionalString("rootPath")
        let recursive = try arguments.bool("EnumerateRecursively", default: true)
        let item = try arguments.optionalIdentifier("item", in: 1...ToolCatalog.offsetRange.upperBound)
        let field = try arguments.optionalChoice("field", among: ToolCatalog.tagFields)
        guard let item else {
            for name in ["field", "character_offset", "max_characters"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it reads one tag in full, so it needs item")
            }
            return try listTags(
                arguments, path: path, index: imageIndex, rootPath: rootPath, recursive: recursive)
        }
        for name in ["limit", "offset"] where arguments.has(name) {
            throw ToolError.badArgument(
                name: name, reason: "it pages the listing and does not apply together with item")
        }
        let characterOffset = try arguments.int(
            "character_offset", default: 0, in: ToolCatalog.offsetRange)
        let maxCharacters = try arguments.int(
            "max_characters", default: ToolCatalog.defaultMaxCharacters,
            in: ToolCatalog.maxCharactersRange)
        let listing = try store.metadataTags(
            path, index: imageIndex, rootPath: rootPath, recursive: recursive)
        guard item <= listing.tags.count else {
            throw ToolError.badArgument(name: "item", reason: "the listing holds \(listing.tags.count) tags")
        }
        return format.wholeTag(
            listing, item: item, field: field ?? "value", characterOffset: characterOffset,
            maxCharacters: maxCharacters, notices: arguments.notices)
    }

    private func listTags(
        _ arguments: Arguments, path: ScopedPath, index imageIndex: Int?, rootPath: String?, recursive: Bool
    ) throws -> String {
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultTagLimit, limits: ToolCatalog.tagLimitRange)
        let listing = try store.metadataTags(
            path, index: imageIndex, rootPath: rootPath, recursive: recursive)
        return format.tags(
            listing, limit: page.limit, offset: page.offset, notices: arguments.notices)
    }

    private func view(_ arguments: Arguments) throws -> ToolOutput {
        let path = try readPath(arguments)
        let imageIndex = try index(arguments)
        let size = try arguments.int(
            "ThumbnailMaxPixelSize", default: ToolCatalog.viewPixelSizeRange.upperBound,
            in: ToolCatalog.viewPixelSizeRange)
        let transform = try arguments.bool("CreateThumbnailWithTransform", default: true)
        let decode = try arguments.optionalChoice(
            "DecodeRequest", among: ToolCatalog.decodeRequests
        ).flatMap { DecodeRequest(rawValue: $0) }
        let image = try store.view(
            path, index: imageIndex, maxPixelSize: size, withTransform: transform,
            decodeRequest: decode)
        return ToolOutput(
            content: [
                .text(format.view(image, withTransform: transform, notices: arguments.notices)),
                .image(data: image.data.base64EncodedString(), mimeType: image.mimeType),
            ], objects: [])
    }

    private func listAuxiliaryData(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let listing = try store.auxiliaryData(path, index: try index(arguments))
        return format.auxiliary(listing, notices: arguments.notices)
    }

    private func convert(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let output = try writePath(arguments, sources: [path])
        var request = ConvertRequest(type: try arguments.requiredString("type"))
        request.indexes = try arguments.optionalIntegers("indexes", in: ToolCatalog.imageIndexRange)
        request.lossyCompressionQuality = try arguments.optionalRatio(
            "LossyCompressionQuality", in: ToolCatalog.qualityRange)
        request.imageMaxPixelSize = try arguments.optionalQuantity(
            "ImageMaxPixelSize", in: ToolCatalog.maxPixelSizeRange)
        request.backgroundColor = try arguments.optionalHexColor("BackgroundColor")
        request.embedThumbnail = try arguments.optionalBool("EmbedThumbnail")
        request.optimizeColorForSharing = try arguments.optionalBool("OptimizeColorForSharing")
        request.preserveGainMap = try arguments.optionalBool("PreserveGainMap")
        request.encodeRequest = try arguments.optionalChoice(
            "EncodeRequest", among: ToolCatalog.encodeRequests
        ).flatMap { EncodeRequest(rawValue: $0) }
        request.pngInterlaceType = try arguments.optionalIdentifier(
            "PNGInterlaceType", in: ToolCatalog.interlaceTypes)
        request.pngCompressionFilter = try arguments.optionalIdentifier(
            "PNGCompressionFilter", in: ToolCatalog.pngFilterRange)
        request.tgaCompression = try arguments.optionalIdentifier(
            "TGACompression", in: ToolCatalog.tgaCompressions)
        if let compression = try arguments.optionalIdentifier(
            "TIFFCompression", in: 0...100_000)
        {
            guard ToolCatalog.tiffCompressions.contains(compression) else {
                throw ToolError.badArgument(
                    name: "TIFFCompression",
                    reason: "one of \(ToolCatalog.tiffCompressions.map(String.init).joined(separator: ", ")) was expected"
                )
            }
            request.tiffCompression = compression
        }
        request.jfifIsProgressive = try arguments.optionalBool("JFIFIsProgressive")
        let receipt = try store.convert(path, request: request, to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }

    private func createThumbnail(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let output = try writePath(arguments, sources: [path])
        let type = try arguments.requiredString("type")
        let imageIndex = try index(arguments)
        let size = try arguments.requiredQuantity(
            "ThumbnailMaxPixelSize", in: ToolCatalog.thumbnailPixelSizeRange)
        var subsample: Int?
        if let factor = try arguments.optionalIdentifier("SubsampleFactor", in: 1...8) {
            guard ToolCatalog.subsampleFactors.contains(factor) else {
                throw ToolError.badArgument(name: "SubsampleFactor", reason: "2, 4 or 8 was expected")
            }
            subsample = factor
        }
        let request = ThumbnailRequest(
            type: type, index: imageIndex, maxPixelSize: size,
            fromImageAlways: try arguments.bool("CreateThumbnailFromImageAlways"),
            fromImageIfAbsent: try arguments.bool("CreateThumbnailFromImageIfAbsent"),
            withTransform: try arguments.bool("CreateThumbnailWithTransform"),
            subsampleFactor: subsample)
        let receipt = try store.createThumbnail(path, request: request, to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }

    private func setMetadata(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let output = try writePath(arguments, sources: [path])
        let items = try arguments.requiredArray("tags")
        guard ToolCatalog.tagChangeRange.contains(items.count) else {
            throw ToolError.badArgument(
                name: "tags",
                reason: "\(ToolCatalog.tagChangeRange.lowerBound) to \(ToolCatalog.tagChangeRange.upperBound) tags were expected"
            )
        }
        let changes = try items.map(Self.change)
        var namespaces: [MetadataNamespace] = []
        for item in try arguments.optionalArray("namespaces") ?? [] {
            guard let fields = item.objectValue else {
                throw ToolError.badArgument(name: "namespaces", reason: "a list of objects was expected")
            }
            try Arguments.requireOnly(
                fields, in: "namespaces",
                allowed: ToolCatalog.argumentNames(ofItemsIn: "namespaces", tool: ToolCatalog.setMetadataName))
            guard let uri = fields["uri"]?.stringValue, !uri.isEmpty,
                let prefix = fields["prefix"]?.stringValue, !prefix.isEmpty
            else {
                throw ToolError.badArgument(
                    name: "namespaces", reason: "each entry needs a text uri and prefix")
            }
            namespaces.append(MetadataNamespace(uri: uri, prefix: prefix))
        }
        let receipt = try store.setMetadata(
            path, changes: changes, namespaces: namespaces, to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }

    static func change(_ item: Value) throws -> MetadataChange {
        guard let fields = item.objectValue else {
            throw ToolError.badArgument(name: "tags", reason: "a list of objects was expected")
        }
        try Arguments.requireOnly(
            fields, in: "tags",
            allowed: ToolCatalog.argumentNames(ofItemsIn: "tags", tool: ToolCatalog.setMetadataName))
        guard let value = fields["value"] else {
            throw ToolError.badArgument(name: "tags", reason: "each tag needs a value (null removes it)")
        }
        switch value {
        case .object:
            throw ToolError.badArgument(
                name: "tags", reason: "a value is a string, number, boolean, list of strings or null")
        case .array(let entries):
            guard entries.allSatisfy({ $0.stringValue != nil }) else {
                throw ToolError.badArgument(name: "tags", reason: "a list value holds strings only")
            }
        default: break
        }
        if let path = fields["path"]?.stringValue, !path.isEmpty {
            guard fields["dictionaryName"] == nil, fields["propertyName"] == nil else {
                throw ToolError.badArgument(
                    name: "tags", reason: "a tag has either path, or dictionaryName and propertyName")
            }
            return .tag(path: path, value: value)
        }
        guard let dictionary = fields["dictionaryName"]?.stringValue, !dictionary.isEmpty,
            let property = fields["propertyName"]?.stringValue, !property.isEmpty
        else {
            throw ToolError.badArgument(
                name: "tags", reason: "a tag has either path, or dictionaryName and propertyName")
        }
        return .property(dictionaryName: dictionary, propertyName: property, value: value)
    }

    private func setOrientation(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let output = try writePath(arguments, sources: [path])
        let orientation = try arguments.optionalIdentifier(
            "Orientation", in: ToolCatalog.orientationRange)
        guard let orientation else { throw ToolError.missingArgument("Orientation") }
        let receipt = try store.setOrientation(path, orientation: orientation, to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }

    private func setDateTime(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let output = try writePath(arguments, sources: [path])
        let dateTime = try arguments.requiredString("DateTime")
        try Self.requireDate(dateTime)
        let receipt = try store.setDateTime(path, dateTime: dateTime, to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }

    static func requireDate(_ text: String) throws {
        let expected =
            "a date as 2021:05:06 07:08:09 or 2021-05-06T07:08:09, without a time zone, was expected"
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let shape = text.map { $0.isNumber ? "9" : String($0) }.joined()
        guard shape == "9999:99:99 99:99:99" || shape == "9999-99-99T99:99:99", numbers.count == 6
        else {
            throw ToolError.badArgument(name: "DateTime", reason: expected)
        }
        var components = DateComponents()
        components.year = numbers[0]
        components.month = numbers[1]
        components.day = numbers[2]
        components.hour = numbers[3]
        components.minute = numbers[4]
        components.second = numbers[5]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = calendar.date(from: components),
            calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
                == components
        else {
            throw ToolError.badArgument(name: "DateTime", reason: "that date or time does not exist")
        }
    }

    private func removeMetadata(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let expected = try arguments.requiredString("expected_name")
        let present = URL(fileURLWithPath: path.path).lastPathComponent
        guard expected.trimmingCharacters(in: .whitespaces)
            .compare(present.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) == .orderedSame
        else { throw ToolError.nameMismatch(expected: expected, present: present) }
        let output = try writePath(arguments, sources: [path])
        let names = try arguments.optionalArray("dictionaries") ?? []
        guard ToolCatalog.dictionaryCountRange.contains(names.count) || names.isEmpty else {
            throw ToolError.badArgument(
                name: "dictionaries",
                reason: "at most \(ToolCatalog.dictionaryCountRange.upperBound) names were expected")
        }
        let dictionaries = try names.map { item -> String in
            guard let name = item.stringValue,
                ToolCatalog.dictionaryNameLengths.contains(name.count),
                name.hasPrefix("{"), name.hasSuffix("}"),
                !name.dropFirst().dropLast().contains(where: { $0 == "{" || $0 == "}" })
            else {
                throw ToolError.badArgument(
                    name: "dictionaries", reason: "names in braces, such as {GPS}, were expected")
            }
            return name
        }
        let excludeGPS = try arguments.bool("ShouldExcludeGPS")
        let excludeXMP = try arguments.bool("ShouldExcludeXMP")
        guard !dictionaries.isEmpty || excludeGPS || excludeXMP else {
            throw ToolError.badArgument(
                name: "dictionaries",
                reason: "name a dictionary, or set ShouldExcludeGPS or ShouldExcludeXMP: nothing was asked to be removed"
            )
        }
        let receipt = try store.removeMetadata(
            path,
            request: RemovalRequest(
                dictionaries: dictionaries, excludeGPS: excludeGPS, excludeXMP: excludeXMP),
            to: output)
        let reencoded =
            "The image was re-encoded, so the pixels of a lossy type may differ from the source's. Location data held in a maker note or in custom XMP is not filtered."
        return format.receipt(receipt, notices: arguments.notices + [reencoded])
    }

    private func exportXMP(_ arguments: Arguments) throws -> String {
        let path = try readPath(arguments)
        let output = try writePath(arguments, sources: [path])
        guard output.path.lowercased().hasSuffix(".xmp") else {
            throw ToolError.badArgument(name: "output_path", reason: "it must end in .xmp")
        }
        let receipt = try store.exportXMP(path, index: try index(arguments), to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }

    private func createSequence(_ arguments: Arguments) throws -> String {
        let items = try arguments.requiredArray("paths")
        guard ToolCatalog.frameCountRange.contains(items.count) else {
            throw ToolError.badArgument(
                name: "paths",
                reason: "\(ToolCatalog.frameCountRange.lowerBound) to \(ToolCatalog.frameCountRange.upperBound) paths were expected"
            )
        }
        let frames = try items.map { item -> SequenceFrame in
            guard let text = item.stringValue else {
                throw ToolError.badArgument(name: "paths", reason: "a list of text paths was expected")
            }
            return SequenceFrame(path: try scope.resolve(text))
        }
        let output = try writePath(arguments, sources: frames.map(\.path))
        let type = try arguments.requiredString("type")
        let loop = try arguments.optionalQuantity("LoopCount", in: ToolCatalog.loopCountRange)
        var delays: [Double]?
        if let given = try arguments.optionalRatios("DelayTime", in: ToolCatalog.delayTimeRange) {
            guard given.count == frames.count else {
                throw ToolError.badArgument(
                    name: "DelayTime",
                    reason: "\(frames.count) numbers were expected, one per path; \(given.count) were given")
            }
            delays = given
        }
        let receipt = try store.createSequence(
            frames, request: SequenceRequest(type: type, loopCount: loop, delayTimes: delays),
            to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }

    private func createSpatialPhoto(_ arguments: Arguments) throws -> String {
        let left = try readPath(arguments, "left")
        let right = try readPath(arguments, "right")
        let output = try writePath(arguments, sources: [left, right])
        guard output.path.lowercased().hasSuffix(".heic") else {
            throw ToolError.badArgument(name: "output_path", reason: "it must end in .heic")
        }
        let baseline = try arguments.requiredDouble("baseline")
        guard ToolCatalog.baselineRange.contains(baseline), baseline > 0 else {
            throw ToolError.badArgument(
                name: "baseline",
                reason: "metres above 0 and up to \(ToolCatalog.baselineRange.upperBound) were expected")
        }
        guard let intrinsics = try arguments.optionalNumbers("Intrinsics"),
            intrinsics.count == ToolCatalog.intrinsicsCount
        else {
            throw ToolError.badArgument(
                name: "Intrinsics", reason: "\(ToolCatalog.intrinsicsCount) numbers were expected")
        }
        let modelType =
            try arguments.optionalChoice("ModelType", among: ToolCatalog.modelTypes)
            ?? "SimplifiedPinhole"
        let disparity = try arguments.requiredQuantity(
            "GroupImageDisparityAdjustment", in: ToolCatalog.disparityRange)
        let receipt = try store.createSpatialPhoto(
            left: left, right: right,
            request: SpatialRequest(
                baselineMeters: baseline, intrinsics: intrinsics, cameraModelType: modelType,
                disparityAdjustment: disparity),
            to: output)
        return format.receipt(receipt, notices: arguments.notices)
    }
}
