import Foundation

/// A loose JSON value. beestat's PHP backend returns DECIMAL columns as
/// strings, booleans as 0/1, and lots of nulls, so the models are mapped by
/// hand from this rather than with strict Codable.
enum JSON: Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    /// Fast zero-exception parser backed by Foundation's C JSON parser.
    static func parse(data: Data) throws -> JSON {
        let raw = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return from(raw)
    }

    private static let cfBoolTypeID = CFBooleanGetTypeID()

    private static func from(_ any: Any) -> JSON {
        switch any {
        case is NSNull:
            return .null
        case let s as String:
            return .string(s)
        case let n as NSNumber:
            if CFGetTypeID(n) == cfBoolTypeID {
                return .bool(n.boolValue)
            }
            return .number(n.doubleValue)
        case let arr as [Any]:
            var out: [JSON] = []
            out.reserveCapacity(arr.count)
            for item in arr { out.append(from(item)) }
            return .array(out)
        case let dict as [String: Any]:
            var out: [String: JSON] = Dictionary(minimumCapacity: dict.count)
            for (k, v) in dict { out[k] = from(v) }
            return .object(out)
        default:
            return .null
        }
    }

    subscript(key: String) -> JSON {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }

    var double: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }

    var int: Int? {
        guard let d = double, d.isFinite, d >= Double(Int.min), d < Double(Int.max) else { return nil }
        return Int(d)
    }

    var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let n):
            if n.isFinite, n == n.rounded(), n >= Double(Int.min), n < Double(Int.max) {
                return String(Int(n))
            }
            return String(n)
        default: return nil
        }
    }

    var bool: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let n): return n != 0
        case .string(let s): return s == "1" || s.lowercased() == "true"
        default: return nil
        }
    }

    var array: [JSON] {
        switch self {
        case .array(let a): return a
        // read_id returns objects keyed by id; treat their values as a list.
        case .object(let o): return Array(o.values)
        default: return []
        }
    }

    var object: [String: JSON] {
        if case .object(let o) = self { return o }
        return [:]
    }

    var isNull: Bool { if case .null = self { return true }; return false }

    /// Converts back into Foundation types suitable for `JSONSerialization`.
    var foundationObject: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n):
            if n.isFinite, n == n.rounded(), n >= Double(Int.min), n < Double(Int.max) {
                return Int(n)
            }
            return n
        case .string(let s): return s
        case .array(let a): return a.map(\.foundationObject)
        case .object(let o): return o.mapValues(\.foundationObject)
        }
    }

    static func int(_ value: Int) -> JSON { .number(Double(value)) }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral,
                ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral,
                ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral,
                ExpressibleByNilLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(floatLiteral value: Double) { self = .number(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(arrayLiteral elements: JSON...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSON)...) {
        self = .object(Dictionary(uniqueKeysWithValues: elements))
    }
    init(nilLiteral: ()) { self = .null }
}
