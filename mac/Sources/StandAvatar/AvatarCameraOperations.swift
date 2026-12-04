import Foundation

/// Epoch-fenced asynchronous camera operations. Invalidation never clears an operation's slot:
/// its own completion must release it, so a late completion cannot clear a newer operation.
public struct AvatarCameraOperations: Sendable {
    public enum Kind: Equatable, Sendable { case checkUse, publish }
    public struct Ticket: Equatable, Sendable {
        fileprivate let epoch: UInt64
        fileprivate let sequence: UInt64
        fileprivate let kind: Kind
    }

    private var epoch: UInt64 = 0
    private var sequence: UInt64 = 0
    private var check: Ticket?
    private var publication: Ticket?

    public init() {}

    public mutating func begin(_ kind: Kind) -> Ticket? {
        switch kind {
        case .checkUse: guard check == nil else { return nil }
        case .publish: guard publication == nil else { return nil }
        }
        sequence &+= 1
        let ticket = Ticket(epoch: epoch, sequence: sequence, kind: kind)
        switch kind {
        case .checkUse: check = ticket
        case .publish: publication = ticket
        }
        return ticket
    }

    /// A false result releases a matching stale slot but authorizes no connection/status writes.
    public mutating func finish(_ ticket: Ticket) -> Bool {
        switch ticket.kind {
        case .checkUse:
            guard check == ticket else { return false }
            check = nil
        case .publish:
            guard publication == ticket else { return false }
            publication = nil
        }
        return ticket.epoch == epoch
    }

    public mutating func invalidate() { epoch &+= 1 }

    public static let capabilityRefreshSeconds: Double = 5

    /// Polling invokes this only for a signed camera build. A new streaming period revalidates
    /// immediately; while in use, a stable numeric device ID cannot keep stale capabilities forever.
    public static func needsCapabilityRefresh(checkedAt: Double, now: Double,
                                             wasInUse: Bool, isInUse: Bool) -> Bool {
        guard isInUse else { return false }
        guard wasInUse, checkedAt.isFinite, now.isFinite, now >= checkedAt else { return true }
        return now - checkedAt >= capabilityRefreshSeconds
    }
}
