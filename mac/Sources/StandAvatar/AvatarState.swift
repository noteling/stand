import Foundation

/// The camera and the preview receive only this small, public description of the speaker.
/// It deliberately has no file paths, URLs, meeting text, memories or credentials.
public enum AvatarDataError: Error, Equatable, LocalizedError {
    case invalid(String)
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "Invalid avatar data: " + reason
        case .tooLarge: return "Avatar data exceeds 4096 bytes."
        }
    }
}

private struct AnyAvatarKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

private func rejectUnknownKeys(_ decoder: Decoder, allowed: Set<String>) throws {
    let keys = try decoder.container(keyedBy: AnyAvatarKey.self).allKeys.map(\.stringValue)
    guard Set(keys).isSubset(of: allowed) else { throw AvatarDataError.invalid("unknown fields") }
}

private func checkedText(_ value: String, field: String, bytes: Int, empty: Bool) throws -> String {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (empty || !text.isEmpty), text.utf8.count <= bytes,
          !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
        throw AvatarDataError.invalid("\(field) must be a single line of at most \(bytes) UTF-8 bytes")
    }
    return text
}

public struct AvatarAppearance: Codable, Equatable, Sendable {
    public let v: Int
    public let style: String
    public let accent: String
    public let preset: String?

    public static let humanPresets = ["portrait-01", "portrait-02", "portrait-03"]
    /// Existing robot records remain v1. Human defaults do not rewrite them.
    public static let robot = try! AvatarAppearance()
    public static let `default` = try! AvatarAppearance.human()

    public init(v: Int = 1, style: String = "robot", accent: String = "#8B5CF6", preset: String? = nil) throws {
        switch (v, style) {
        case (1, "robot"):
            guard preset == nil else { throw AvatarDataError.invalid("robot appearance has no preset") }
        case (2, "human"):
            guard let preset, Self.humanPresets.contains(preset) else {
                throw AvatarDataError.invalid("unsupported human portrait preset")
            }
        default: throw AvatarDataError.invalid("unsupported appearance version or style")
        }
        guard accent.utf8.count == 7, accent.first == "#",
              accent.dropFirst().unicodeScalars.allSatisfy({
                  (48...57).contains($0.value) || (65...70).contains($0.value) || (97...102).contains($0.value)
              }) else { throw AvatarDataError.invalid("accent must be #RRGGBB") }
        self.v = v
        self.style = style
        self.accent = accent.uppercased()
        self.preset = preset
    }

    public static func human(preset: String = "portrait-01", accent: String = "#8B5CF6") throws -> Self {
        try Self(v: 2, style: "human", accent: accent, preset: preset)
    }

    private enum CodingKeys: String, CodingKey { case v, style, accent, preset }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(Int.self, forKey: .v)
        try rejectUnknownKeys(decoder, allowed: version == 1 ? ["v", "style", "accent"] : ["v", "style", "accent", "preset"])
        try self.init(v: version,
                      style: values.decode(String.self, forKey: .style),
                      accent: values.decode(String.self, forKey: .accent),
                      preset: values.decodeIfPresent(String.self, forKey: .preset))
    }

    public static func decode(_ data: Data) throws -> AvatarAppearance {
        guard data.count <= AvatarState.maximumEncodedBytes else { throw AvatarDataError.tooLarge }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

public enum AvatarActivity: String, Codable, Equatable, Sendable {
    case idle, listening, speaking, thinking, offline
}

public struct AvatarState: Codable, Equatable, Sendable {
    public static let maximumEncodedBytes = 4096

    public let v: Int
    public let name: String
    public let role: String
    public let appearance: AvatarAppearance
    public let activity: AvatarActivity
    public let mouth: Double

    public init(v: Int = 1, name: String, role: String = "", appearance: AvatarAppearance = .default,
                activity: AvatarActivity = .idle, mouth: Double = 0) throws {
        guard v == 1 else { throw AvatarDataError.invalid("unsupported state version") }
        guard mouth.isFinite, (0...1).contains(mouth) else { throw AvatarDataError.invalid("mouth must be from 0 to 1") }
        self.v = v
        self.name = try checkedText(name, field: "name", bytes: 120, empty: false)
        self.role = try checkedText(role, field: "role", bytes: 300, empty: true)
        self.appearance = appearance
        self.activity = activity
        self.mouth = mouth
    }

    private enum CodingKeys: String, CodingKey { case v, name, role, appearance, activity, mouth }

    public init(from decoder: Decoder) throws {
        try rejectUnknownKeys(decoder, allowed: ["v", "name", "role", "appearance", "activity", "mouth"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(v: values.decode(Int.self, forKey: .v), name: values.decode(String.self, forKey: .name),
                      role: values.decodeIfPresent(String.self, forKey: .role) ?? "",
                      appearance: values.decodeIfPresent(AvatarAppearance.self, forKey: .appearance) ?? .robot,
                      activity: values.decode(AvatarActivity.self, forKey: .activity),
                      mouth: values.decodeIfPresent(Double.self, forKey: .mouth) ?? 0)
    }

    public static func decode(_ data: Data) throws -> AvatarState {
        guard data.count <= maximumEncodedBytes else { throw AvatarDataError.tooLarge }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    public func encoded() throws -> Data {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maximumEncodedBytes else { throw AvatarDataError.tooLarge }
        return data
    }

    public func updating(activity: AvatarActivity? = nil, mouth: Double? = nil, appearance: AvatarAppearance? = nil) throws -> AvatarState {
        try AvatarState(v: v, name: name, role: role, appearance: appearance ?? self.appearance,
                        activity: activity ?? self.activity, mouth: mouth ?? self.mouth)
    }
}
