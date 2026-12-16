import Foundation

/// One field of a change that can also be emptied: left alone, set to a value, or cleared. On the wire that is the key
/// missing, the value, or `null`; on disk the same, so a change waiting in the outbox keeps all three.
///
/// There is no `nil` here on purpose: a field is cleared only by writing `.cleared` (or `.to(nil)` when copying a value
/// that may be empty), never by an optional that happened to be nil.
enum PatchField<Value: Hashable & Sendable>: Hashable, Sendable {
    case unchanged
    case set(Value)
    case cleared

    /// The field set to `value`, or cleared when there is none: for copying a field as it is (Undo, a restored task).
    static func to(_ value: Value?) -> PatchField {
        if let value { .set(value) } else { .cleared }
    }

    var isUnchanged: Bool {
        if case .unchanged = self { true } else { false }
    }

    /// The value it sets; nil when it leaves the field alone or clears it.
    var value: Value? {
        if case .set(let v) = self { v } else { nil }
    }

    /// This change with `later` made after it: `later` wins wherever it says something.
    func then(_ later: PatchField) -> PatchField {
        later.isUnchanged ? self : later
    }

    /// What a field that holds `current` holds after this change.
    func applied(to current: Value?) -> Value? {
        switch self {
        case .unchanged: current
        case .set(let v): v
        case .cleared: nil
        }
    }
}

extension KeyedEncodingContainer {
    /// Writes a field of a change: nothing when it is unchanged, `null` when it is cleared.
    mutating func encodeField<V: Encodable & Hashable & Sendable>(_ field: PatchField<V>, forKey key: Key) throws {
        switch field {
        case .unchanged: break
        case .set(let v): try encode(v, forKey: key)
        case .cleared: try encodeNil(forKey: key)
        }
    }
}

extension KeyedDecodingContainer {
    /// Reads a field of a change: unchanged when the key is missing, cleared when it is `null`.
    func decodeField<V: Decodable & Hashable & Sendable>(_ type: V.Type, forKey key: Key) throws -> PatchField<V> {
        guard contains(key) else { return .unchanged }
        if try decodeNil(forKey: key) { return .cleared }
        return .set(try decode(V.self, forKey: key))
    }
}
