/// Decides when the model has been unused for long enough to leave the memory.
/// The time runs from the last use or from the end of the last work, and does
/// not run while the Mac sleeps.
public struct IdleTimer: Sendable {
    /// Nil: never.
    public var limit: Duration?
    private var last: SuspendingClock.Instant

    public init(limit: Duration?, now: SuspendingClock.Instant = .now) { self.limit = limit; last = now }

    public mutating func used(now: SuspendingClock.Instant = .now) { last = now }

    /// To be called now and then. Work in progress counts as use.
    public mutating func isOver(busy: Bool, now: SuspendingClock.Instant = .now) -> Bool {
        if busy { last = now }
        guard let limit, !busy else { return false }
        return now - last >= limit
    }
}
