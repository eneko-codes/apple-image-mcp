import Foundation

public struct CanonicalPath: Sendable, Equatable {
    public let path: String

    public init(path: String) {
        self.path = path
    }
}

public enum FolderState: String, Sendable, Equatable {
    case reachable
    case missing
    case macOSRefused
    case modeRefused
}

public struct ImageTypeIdentifier: Sendable, Equatable {
    public let identifier: String
    public let isReadable: Bool
    public let isWritable: Bool

    public init(identifier: String, isReadable: Bool, isWritable: Bool) {
        self.identifier = identifier
        self.isReadable = isReadable
        self.isWritable = isWritable
    }
}

public struct ImageProperties: Sendable, Equatable {
    public let type: String?
    public let imageCount: Int
    public let primaryIndex: Int
    public let index: Int
    public let sourceStatus: String
    public let imageStatus: String
    public let container: Value
    public let image: Value

    public init(
        type: String?, imageCount: Int, primaryIndex: Int, index: Int, sourceStatus: String,
        imageStatus: String, container: Value, image: Value
    ) {
        self.type = type
        self.imageCount = imageCount
        self.primaryIndex = primaryIndex
        self.index = index
        self.sourceStatus = sourceStatus
        self.imageStatus = imageStatus
        self.container = container
        self.image = image
    }
}

public struct ImageTag: Sendable, Equatable {
    public let path: String
    public let namespace: String?
    public let prefix: String?
    public let name: String?
    public let type: String
    public let value: Value
    public let qualifiers: [Value]

    public init(
        path: String, namespace: String?, prefix: String?, name: String?, type: String,
        value: Value, qualifiers: [Value]
    ) {
        self.path = path
        self.namespace = namespace
        self.prefix = prefix
        self.name = name
        self.type = type
        self.value = value
        self.qualifiers = qualifiers
    }
}

public struct ImageTags: Sendable, Equatable {
    public let tags: [ImageTag]
    public let source: String
    public let imageCount: Int?
    public let index: Int?

    public init(tags: [ImageTag], source: String, imageCount: Int?, index: Int?) {
        self.tags = tags
        self.source = source
        self.imageCount = imageCount
        self.index = index
    }
}

public struct ViewedImage: Sendable, Equatable {
    public let data: Data
    public let mimeType: String
    public let width: Int
    public let height: Int
    public let sourceWidth: Int
    public let sourceHeight: Int
    public let imageCount: Int
    public let index: Int

    public init(
        data: Data, mimeType: String, width: Int, height: Int, sourceWidth: Int, sourceHeight: Int,
        imageCount: Int, index: Int
    ) {
        self.data = data
        self.mimeType = mimeType
        self.width = width
        self.height = height
        self.sourceWidth = sourceWidth
        self.sourceHeight = sourceHeight
        self.imageCount = imageCount
        self.index = index
    }
}

public struct AuxiliaryEntry: Sendable, Equatable {
    public let type: String
    public let dataDescription: Value
    public let metadata: Value
    public let colorSpace: String?
    public let byteCount: Int

    public init(
        type: String, dataDescription: Value, metadata: Value, colorSpace: String?, byteCount: Int
    ) {
        self.type = type
        self.dataDescription = dataDescription
        self.metadata = metadata
        self.colorSpace = colorSpace
        self.byteCount = byteCount
    }
}

public struct AuxiliaryListing: Sendable, Equatable {
    public let entries: [AuxiliaryEntry]
    public let imageCount: Int
    public let index: Int

    public init(entries: [AuxiliaryEntry], imageCount: Int, index: Int) {
        self.entries = entries
        self.imageCount = imageCount
        self.index = index
    }
}

public struct ImageFacts: Sendable, Equatable {
    public let width: Int?
    public let height: Int?
    public let depth: Int?
    public let orientation: Int?
    public let hasAlpha: Bool?

    public init(width: Int?, height: Int?, depth: Int?, orientation: Int?, hasAlpha: Bool?) {
        self.width = width
        self.height = height
        self.depth = depth
        self.orientation = orientation
        self.hasAlpha = hasAlpha
    }
}

public struct ImageReceipt: Sendable, Equatable {
    public let path: String
    public let type: String?
    public let bytes: Int
    public let images: [ImageFacts]
    public let details: [String: Value]

    public init(
        path: String, type: String?, bytes: Int, images: [ImageFacts],
        details: [String: Value] = [:]
    ) {
        self.path = path
        self.type = type
        self.bytes = bytes
        self.images = images
        self.details = details
    }
}

public enum EncodeRequest: String, Sendable, CaseIterable {
    case toSDR = "ToSDR"
    case toISOHDR = "ToISOHDR"
    case toISOGainmap = "ToISOGainmap"
}

public enum DecodeRequest: String, Sendable, CaseIterable {
    case toSDR = "ToSDR"
    case toHDR = "ToHDR"
}

public struct ConvertRequest: Sendable, Equatable {
    public var type: String
    public var indexes: [Int]?
    public var lossyCompressionQuality: Double?
    public var imageMaxPixelSize: Int?
    public var backgroundColor: String?
    public var embedThumbnail: Bool?
    public var optimizeColorForSharing: Bool?
    public var preserveGainMap: Bool?
    public var encodeRequest: EncodeRequest?
    public var pngInterlaceType: Int?
    public var pngCompressionFilter: Int?
    public var tgaCompression: Int?
    public var tiffCompression: Int?
    public var jfifIsProgressive: Bool?

    public init(type: String) {
        self.type = type
    }
}

public struct ThumbnailRequest: Sendable, Equatable {
    public var type: String
    public var index: Int?
    public var maxPixelSize: Int
    public var fromImageAlways: Bool
    public var fromImageIfAbsent: Bool
    public var withTransform: Bool
    public var subsampleFactor: Int?

    public init(
        type: String, index: Int? = nil, maxPixelSize: Int, fromImageAlways: Bool = false,
        fromImageIfAbsent: Bool = false, withTransform: Bool = false, subsampleFactor: Int? = nil
    ) {
        self.type = type
        self.index = index
        self.maxPixelSize = maxPixelSize
        self.fromImageAlways = fromImageAlways
        self.fromImageIfAbsent = fromImageIfAbsent
        self.withTransform = withTransform
        self.subsampleFactor = subsampleFactor
    }
}

public enum MetadataChange: Sendable, Equatable {
    case tag(path: String, value: Value)
    case property(dictionaryName: String, propertyName: String, value: Value)
}

public struct MetadataNamespace: Sendable, Equatable {
    public let uri: String
    public let prefix: String

    public init(uri: String, prefix: String) {
        self.uri = uri
        self.prefix = prefix
    }
}

public struct RemovalRequest: Sendable, Equatable {
    public var dictionaries: [String]
    public var excludeGPS: Bool
    public var excludeXMP: Bool

    public init(dictionaries: [String], excludeGPS: Bool, excludeXMP: Bool) {
        self.dictionaries = dictionaries
        self.excludeGPS = excludeGPS
        self.excludeXMP = excludeXMP
    }
}

public struct SequenceFrame: Sendable, Equatable {
    public let path: ScopedPath
    public init(path: ScopedPath) { self.path = path }
}

public struct SequenceRequest: Sendable, Equatable {
    public var type: String
    public var loopCount: Int?
    public var delayTimes: [Double]?

    public init(type: String, loopCount: Int?, delayTimes: [Double]?) {
        self.type = type
        self.loopCount = loopCount
        self.delayTimes = delayTimes
    }
}

public struct SpatialRequest: Sendable, Equatable {
    public var baselineMeters: Double
    public var intrinsics: [Double]
    public var cameraModelType: String
    public var disparityAdjustment: Int

    public init(
        baselineMeters: Double, intrinsics: [Double], cameraModelType: String,
        disparityAdjustment: Int
    ) {
        self.baselineMeters = baselineMeters
        self.intrinsics = intrinsics
        self.cameraModelType = cameraModelType
        self.disparityAdjustment = disparityAdjustment
    }
}
