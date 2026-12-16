import Foundation

/// Any app can send these. No arguments, no batches and no supplied text.
public enum LaunchAction: String {
    case attend = "stand://attend"
    case end = "stand://end"

    public init?(_ urls: [URL], root: URL) {
        guard urls.count == 1, let action = Self(rawValue: urls[0].absoluteString),
              BrainSettings.load(root: root).permitsLaunch else { return nil }
        self = action
    }

    /// An explicitly empty brief is fine. Don't silently replace a missing or
    /// unreadable one with stale panel text or an unbriefed meeting.
    public static func readBrief(root: URL) throws -> String {
        try String(contentsOf: root.appendingPathComponent("brief.md"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
