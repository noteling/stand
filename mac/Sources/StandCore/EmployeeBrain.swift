import Foundation
import StandAvatar

/// An employee supplies identity and content; the voice connection supplies delivery.
public struct EmployeeVoiceIdentity: Sendable {
    public let name: String
    public let persona: String
    public let aliases: [String]
    public let role: String
    public let appearance: AvatarAppearance
    public init(name: String, persona: String, aliases: [String], role: String = "", appearance: AvatarAppearance = .default) {
        self.name = name; self.persona = persona; self.aliases = aliases
        self.role = role; self.appearance = appearance
    }
}

public enum MeetingObservation: Sendable {
    case heard(String)
    case spoken(String, played: Bool, cutAt: Double?)
    case note(String)
}

public protocol EmployeeBrain: Brain {
    var identity: EmployeeVoiceIdentity? { get }
    var onMeetingEnded: (@Sendable (String) -> Void)? { get set }
    /// The employee withdrew its meeting sheet (stand#9). Final for the meeting. The flag says
    /// whether the line named this meeting; one that doesn't is a no-op Stand only logs.
    var onSheetWithdrawn: (@Sendable (_ forThisMeeting: Bool) -> Void)? { get set }
    func observe(_ observation: MeetingObservation)
    /// An answer whose request carries what it is for (`"purpose":"sheet"` for the sheet).
    func answer(_ question: String, purpose: String) async throws -> String
}

public extension EmployeeBrain {
    func answer(_ question: String, purpose: String) async throws -> String { try await answer(question) }
}

/// stand#30: one line the employee chose to say itself (Floor's `say`), opt-in `syntheticsSay`.
public struct SayRequest: Sendable, Equatable {
    public let meeting: String
    public let id: String
    public let text: String
    public init(meeting: String, id: String, text: String) { self.meeting = meeting; self.id = id; self.text = text }
}

/// How a `say` ended: exactly one per `say`, sent back as `say_done`.
public enum SayOutcome: Sendable, Equatable {
    /// Stand's audio timeline ran out (`playUntil`), after this many seconds of sound.
    case played(seconds: Double)
    /// Stopped after this many seconds of sound: `hush`, `room_spoke`, `note` or `meeting_end`.
    case cut(at: Double, reason: String)
    /// Speech failed: before any sound (`cutAt` nil) or part-way.
    case failed(reason: String, cutAt: Double?)
    /// Never started: `busy`, `wrong_meeting`, `not_ready` or `empty`.
    case refused(String)

    /// The `say_done` line, without `v` (the connection adds it).
    public func line(id: String) -> [String: Any] {
        // Two decimals, written as such: a Double 2.41 serializes as 2.4100000000000001.
        func seconds(_ value: Double) -> NSDecimalNumber { NSDecimalNumber(string: String(format: "%.2f", max(0, value))) }
        var line: [String: Any] = ["type": "say_done", "id": id]
        switch self {
        case .played(let played): line["outcome"] = "played"; line["played_s"] = seconds(played)
        case .cut(let at, let reason): line["outcome"] = "cut"; line["cut_at"] = seconds(at); line["reason"] = reason
        case .failed(let reason, let cutAt):
            line["outcome"] = "failed"; line["reason"] = reason
            if let cutAt { line["cut_at"] = seconds(cutAt) }
        case .refused(let reason): line["outcome"] = "refused"; line["reason"] = reason
        }
        return line
    }
}

/// The employee's side of `say`. Brains that don't speak the wire keep the defaults: no line
/// ever arrives, and an outcome goes nowhere.
public protocol EmployeeSaying: AnyObject {
    /// The meeting this connection named in `begin`; a `say` for another is refused.
    var meetingID: String { get }
    var onSay: (@Sendable (SayRequest) -> Void)? { get set }
    func sayDone(_ id: String, _ outcome: SayOutcome)
}

/// One correlated employee answer permits one voice turn. Never permits speech on a
/// timeout, old answer, interruption, new request or reconnection. Content fidelity
/// inside the permitted turn is still a voice-model property, not proven by this gate.
///
/// Opt-in sheet mode (`syntheticsSheet`, off by default): when the employee wrote a sheet
/// before the meeting, it approved those words in advance, so a voice turn may also play
/// while no look-up is outstanding. Such a turn is `fromSheet`; Stand logs it and passes
/// its words back to the employee as spoken. Without a sheet the gate is as above.
/// "Outstanding" is the session's own list of unanswered look-ups, passed in on every
/// call: `revoke()` ends a turn's permit, never the employee's work on a question.
public struct EmployeeSpeechGate {
    private var requested: String?
    private var authorized = false
    /// True only when the employee supplied a sheet and the setting is on, until the
    /// employee withdraws it (stand#9); there is no way back on for the meeting.
    public private(set) var sheet: Bool
    /// stand#21: a room turn passed with nothing said and nothing looked up, so the employee may not
    /// have seen what was said: no sheet turn until the next answered look-up. Only with a sheet in force.
    public private(set) var paused = false
    public init(sheet: Bool = false) { self.sheet = sheet }
    public func mayPlay(lookUpOutstanding: Bool) -> Bool {
        authorized || fromSheet(lookUpOutstanding: lookUpOutstanding)
    }
    /// A turn the sheet permits: sheet mode, no correlated answer, no look-up outstanding.
    public func fromSheet(lookUpOutstanding: Bool) -> Bool {
        sheet && !paused && !authorized && requested == nil && !lookUpOutstanding
    }
    /// The call whose answer would permit the next turn, while it has not been revoked.
    public var requestedID: String? { requested }
    public mutating func request(_ id: String) { requested = id; authorized = false }
    @discardableResult public mutating func authorize(_ id: String) -> Bool {
        guard requested == id else { return false }
        authorized = true
        return true
    }
    /// The sheet is withdrawn: from now on only a correlated answer permits a turn.
    public mutating func withdrawSheet() { sheet = false; paused = false }
    /// Pauses sheet turns; false when there is no sheet in force or it is paused already.
    @discardableResult public mutating func pauseSheet() -> Bool {
        guard sheet, !paused else { return false }
        paused = true
        return true
    }
    /// Ends a pause; false when nothing was paused. A withdrawn sheet stays withdrawn.
    @discardableResult public mutating func resumeSheet() -> Bool {
        guard sheet, paused else { return false }
        paused = false
        return true
    }
    public mutating func revoke() { requested = nil; authorized = false }
    public mutating func voiceTurnEnded() { if authorized { revoke() } }
}
