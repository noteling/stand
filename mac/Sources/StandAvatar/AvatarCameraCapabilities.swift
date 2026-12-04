import Foundation

/// A camera advertises the public wire formats its *running extension* understands.
/// Never infer these from the bundled app: an older activated extension may still be serving frames.
public struct AvatarCameraCapabilities: Codable, Equatable, Sendable {
    public static let maximumEncodedBytes = 256
    public let state: Int
    public let appearance: [Int]

    public static let robotOnly = AvatarCameraCapabilities(versions: [1])
    public static let current = AvatarCameraCapabilities(versions: [1, 2])

    private init(versions: [Int]) {
        state = 1
        appearance = versions
    }

    private enum CodingKeys: String, CodingKey { case state, appearance }
    private struct Key: CodingKey {
        let stringValue: String
        let intValue: Int? = nil
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: Key.self).allKeys.map(\.stringValue)
        guard Set(keys) == Set(["state", "appearance"]) else {
            throw AvatarDataError.invalid("unsupported camera capability fields")
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(Int.self, forKey: .state)
        let versions = try values.decode([Int].self, forKey: .appearance)
        guard version == 1, (1...2).contains(versions.count), Set(versions).count == versions.count,
              versions.contains(1), versions.allSatisfy({ $0 == 1 || $0 == 2 }) else {
            throw AvatarDataError.invalid("unsupported camera wire versions")
        }
        self.init(versions: versions.sorted())
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumEncodedBytes else {
            throw AvatarDataError.invalid("camera capabilities exceed \(maximumEncodedBytes) bytes")
        }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    /// Old cameras have no capability property. Invalid new properties get the same conservative baseline.
    public static func resolve(_ data: Data?) -> Self {
        guard let data, let parsed = try? decode(data) else { return .robotOnly }
        return parsed
    }

    public func encoded() throws -> Data {
        let result = try JSONEncoder().encode(self)
        guard result.count <= Self.maximumEncodedBytes else {
            throw AvatarDataError.invalid("camera capabilities exceed \(Self.maximumEncodedBytes) bytes")
        }
        return result
    }

    public func requiresFallback(for value: AvatarState) -> Bool {
        !appearance.contains(value.appearance.v)
    }

    /// Appearance downgrade must never change the person, activity, speech envelope, or outer state version.
    public func adapting(_ value: AvatarState) throws -> AvatarState {
        guard requiresFallback(for: value) else { return value }
        let robot = try AvatarAppearance(v: 1, style: "robot", accent: value.appearance.accent)
        return try value.updating(appearance: robot)
    }
}
