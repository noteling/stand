import Foundation

/// Correlation, not a credential. Only caller-generated, canonical v4 IDs.
public struct SessionRequest {
    public let meeting: String
    public let home: String
    public let action: String

    public init?(_ data: Data) {
        guard let fields = try? JSONDecoder().decode([String: String].self, from: data),
              fields.count == 3, let action = fields["action"], ["attend", "end"].contains(action),
              let home = fields["home"], home.hasPrefix("/"), !home.utf8.contains(0),
              let id = fields["meeting"], id.utf8.count == 42,
              id.range(of: "^stand-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$",
                       options: .regularExpression) != nil else { return nil }
        self.meeting = id
        self.home = home
        self.action = action
    }

    public func matches(_ settings: BrainSettings) -> Bool {
        settings.permitsLaunch && home.utf8.elementsEqual(NotesSource.expand(settings.syntheticsHome).utf8)
    }

    /// Retain an empty marker across restarts; creation failure is fail-closed.
    public func consume(in directory: URL) -> Bool {
        let fd = open(directory.appendingPathComponent(meeting).path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }
}
