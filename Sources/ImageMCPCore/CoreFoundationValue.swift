import CoreFoundation
import CoreGraphics
import Foundation
import ImageIO

enum CoreFoundationValue {

    static func value(from object: Any?) -> Value {
        guard let object else { return .null }
        if object is NSNull { return .null }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            if CFNumberIsFloatType(number) { return .double(number.doubleValue) }
            return .int(number.intValue)
        }
        if let text = object as? String { return .string(text) }
        if let data = object as? Data { return .string("<\(data.count) bytes>") }
        if let date = object as? Date { return .string(date.formatted(.iso8601)) }
        if let list = object as? [Any] { return .array(list.map { value(from: $0) }) }
        if let table = object as? [AnyHashable: Any] {
            var fields: [String: Value] = [:]
            for (key, entry) in table { fields["\(key)"] = value(from: entry) }
            return .object(fields)
        }
        let reference = object as CFTypeRef
        if CFGetTypeID(reference) == CGImageMetadataTagGetTypeID() {
            return value(fromTag: reference as! CGImageMetadataTag)
        }
        if CFGetTypeID(reference) == CGImageMetadataGetTypeID() {
            return .array(tags(of: reference as! CGImageMetadata).map { tagSummary($0) })
        }
        if CFGetTypeID(reference) == CGColorSpace.typeID {
            let space = reference as! CGColorSpace
            return .string((space.name as String?) ?? "unnamed color space")
        }
        return .string(String(describing: object))
    }

    static func value(fromTag tag: CGImageMetadataTag) -> Value {
        value(from: CGImageMetadataTagCopyValue(tag))
    }

    static func tags(of metadata: CGImageMetadata) -> [(path: String, tag: CGImageMetadataTag)] {
        var found: [(String, CGImageMetadataTag)] = []
        CGImageMetadataEnumerateTagsUsingBlock(
            metadata, nil, [kCGImageMetadataEnumerateRecursively: true] as CFDictionary
        ) { path, tag in
            found.append((path as String, tag))
            return true
        }
        return found
    }

    static func tagSummary(_ entry: (path: String, tag: CGImageMetadataTag)) -> Value {
        .object([
            "path": .string(entry.path),
            "value": value(fromTag: entry.tag),
        ])
    }

    static func object(from value: Value) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let flag): return NSNumber(value: flag)
        case .int(let number): return NSNumber(value: number)
        case .double(let number): return NSNumber(value: number)
        case .string(let text): return text
        case .array(let items): return items.map { object(from: $0) }
        case .object(let fields): return fields.mapValues { object(from: $0) }
        }
    }

    static func matches(requested: Value, found: Value) -> Bool {
        switch (requested, found) {
        case (.string(let left), .string(let right)): return left == right
        case (.bool(let left), .bool(let right)): return left == right
        case (.bool(let left), .int(let right)): return (left ? 1 : 0) == right
        case (.array(let left), .array(let right)):
            return left.count == right.count
                && zip(left, right).allSatisfy { matches(requested: $0, found: $1) }
        case (.object(let left), .object(let right)):
            return left.allSatisfy { key, entry in
                right[key].map { matches(requested: entry, found: $0) } ?? false
            }
        default:
            if let left = requested.doubleValue, let right = found.doubleValue {
                return abs(left - right) <= 1e-6 * Swift.max(1, abs(left))
            }
            if let left = requested.doubleValue, let text = found.stringValue,
                let right = Double(text)
            {
                return abs(left - right) <= 1e-6 * Swift.max(1, abs(left))
            }
            if let left = requested.stringValue, let right = found.doubleValue,
                let parsed = Double(left)
            {
                return abs(parsed - right) <= 1e-6 * Swift.max(1, abs(parsed))
            }
            return requested == found
        }
    }
}
