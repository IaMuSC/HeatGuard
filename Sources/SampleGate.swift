import Foundation

/// Allows at most one power sample in flight. Each started sample gets a ticket;
/// its completion is applied only while that ticket is still the current one.
/// If a sample never completes, `abandon()` frees the gate so polling resumes,
/// and the late completion of the abandoned sample is ignored.
/// Used only from the main queue.
public struct SampleGate {
    private var nextTicket = 0
    public private(set) var current: Int?

    public init() {}

    /// Returns a ticket for a new sample, or nil when one is already in flight.
    public mutating func begin() -> Int? {
        guard current == nil else { return nil }
        nextTicket += 1
        current = nextTicket
        return nextTicket
    }

    /// Clears the gate and returns true only when `ticket` is the sample in flight.
    public mutating func finish(_ ticket: Int) -> Bool {
        guard current == ticket else { return false }
        current = nil
        return true
    }

    /// Gives up on the sample in flight so the next `begin()` proceeds.
    public mutating func abandon() {
        current = nil
    }
}
