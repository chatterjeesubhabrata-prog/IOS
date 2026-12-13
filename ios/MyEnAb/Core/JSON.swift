import Foundation

/// A string coding key, so models can decode snake_case fields explicitly and tolerate
/// missing or null values (the server leaves many fields out).
struct K: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

/// Second name for `K`: inside `KeyedDecodingContainer` the name `K` means its own generic parameter.
typealias FieldKey = K

extension KeyedDecodingContainer where Key == FieldKey {
    /// Value for `key`, or `fallback` when it is missing, null or of another type.
    func v<T: Decodable>(_ key: String, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: FieldKey(key))) ?? fallback
    }
    /// Optional value for `key` (nil when missing, null or of another type).
    func opt<T: Decodable>(_ key: String) -> T? {
        (try? decodeIfPresent(T.self, forKey: FieldKey(key))) ?? nil
    }
    /// Required value: decoding fails without it.
    func req<T: Decodable>(_ key: String) throws -> T {
        try decode(T.self, forKey: FieldKey(key))
    }
}

/// Free-form JSON (admin API responses, reposted posts, WebSocket frames).
enum JSONValue: Codable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value") }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }
    var int: Int {
        switch self {
        case .number(let n): return n.isFinite ? Int(n) : 0
        case .string(let s): return Int(s) ?? 0
        default: return 0
        }
    }
    var double: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }
    var bool: Bool { boolValue ?? false }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    var array: [JSONValue] { if case .array(let a) = self { return a }; return [] }
    var object: [String: JSONValue] { if case .object(let o) = self { return o }; return [:] }
    var isNull: Bool { if case .null = self { return true }; return false }

    /// Decodes this value into a model type.
    func decode<T: Decodable>(_ type: T.Type) -> T? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func parse(_ data: Data) -> JSONValue? { try? JSONDecoder().decode(JSONValue.self, from: data) }
    static func parse(_ text: String) -> JSONValue? { parse(Data(text.utf8)) }
}

enum NumberFormat {
    static func grouped(_ n: Int) -> String { n.formatted(.number) }
}
