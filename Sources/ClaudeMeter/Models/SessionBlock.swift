import Foundation

/// A Claude "session" is a rolling 5-hour window that opens with your first
/// activity and resets 5 hours later. This mirrors how the subscription plans
/// meter usage, and is the unit the menu-bar gauge reports on.
struct SessionBlock: Equatable {
    /// Window start, floored to the hour of the first activity in the block.
    let start: Date
    /// Window end (`start + 5h`); when the plan allotment resets.
    let end: Date
    /// Timestamp of the most recent activity in the block.
    let lastActivity: Date
    let records: [UsageRecord]

    var cost: Double { Pricing.cost(of: records) }
    var billableTokens: Int { records.reduce(0) { $0 + $1.billableTokens } }

    func isActive(now: Date) -> Bool {
        now >= start && now < end
    }

    /// Time until the plan allotment resets, or `nil` if the window has closed.
    func timeRemaining(now: Date) -> TimeInterval? {
        let remaining = end.timeIntervalSince(now)
        return remaining > 0 ? remaining : nil
    }
}

enum SessionBlocks {
    static let sessionDuration: TimeInterval = 5 * 60 * 60

    /// Group records into 5-hour session blocks, the same way Claude's usage
    /// windows behave: a new block starts when a record falls more than 5 hours
    /// after the block start *or* more than 5 hours after the previous record.
    static func build(from records: [UsageRecord],
                      sessionDuration: TimeInterval = sessionDuration) -> [SessionBlock] {
        let sorted = records.filter { $0.timestamp != .distantPast }
            .sorted { $0.timestamp < $1.timestamp }
        guard !sorted.isEmpty else { return [] }

        var blocks: [SessionBlock] = []
        var current: [UsageRecord] = []
        var blockStart = floorToHour(sorted[0].timestamp)
        var lastTime = sorted[0].timestamp

        func flush() {
            guard let first = current.first else { return }
            let start = floorToHour(first.timestamp)
            blocks.append(SessionBlock(
                start: start,
                end: start.addingTimeInterval(sessionDuration),
                lastActivity: current.last?.timestamp ?? start,
                records: current
            ))
        }

        for record in sorted {
            let sinceBlockStart = record.timestamp.timeIntervalSince(blockStart)
            let sinceLast = record.timestamp.timeIntervalSince(lastTime)
            if sinceBlockStart >= sessionDuration || sinceLast >= sessionDuration {
                flush()
                current = []
                blockStart = floorToHour(record.timestamp)
            }
            current.append(record)
            lastTime = record.timestamp
        }
        flush()
        return blocks
    }

    /// The block covering `now`, if usage is currently active.
    static func active(in blocks: [SessionBlock], now: Date = Date()) -> SessionBlock? {
        blocks.last { $0.isActive(now: now) }
    }

    static func floorToHour(_ date: Date) -> Date {
        let interval = date.timeIntervalSinceReferenceDate
        let floored = (interval / 3600).rounded(.down) * 3600
        return Date(timeIntervalSinceReferenceDate: floored)
    }
}
