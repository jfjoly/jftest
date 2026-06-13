import Foundation

/// Plan-allotment view: what the always-visible gauge reports.
struct PlanUsage: Equatable {
    let usedUSD: Double
    let limitUSD: Double

    /// 0...1, capped — the gauge fill.
    var fraction: Double {
        guard limitUSD > 0 else { return 0 }
        return min(usedUSD / limitUSD, 1.0)
    }
    var isFull: Bool { usedUSD >= limitUSD }
    var overflowUSD: Double { max(usedUSD - limitUSD, 0) }
}

/// Raw API view: the measured dollar value and token breakdown of everything in
/// the current window. Shown in the detailed view, not the gauge.
struct ApiUsage: Equatable {
    let costUSD: Double
    let inputTokens: Int
    let outputTokens: Int
    let cacheCreationTokens: Int
    let cacheReadTokens: Int
    /// Cost split by model id, for the detailed breakdown.
    let costByModel: [String: Double]
}

/// Extra-credit (paid overflow) state, with the three situations the user asked
/// to distinguish visually.
enum ExtraCreditsStatus: Equatable {
    /// Plan allotment not yet exhausted — no overflow.
    case notInUse
    /// Over the plan and paying out of extra credits.
    /// `remainingUSD` is `nil` when the balance is unknown/unlimited.
    case inUse(usedUSD: Double, remainingUSD: Double?)
    /// Over the plan but no extra credits are available (not enabled, or balance
    /// exhausted). Usage is effectively blocked until the window resets.
    case unavailable(neededUSD: Double)
}

/// The full computed state at a point in time.
struct UsageSnapshot: Equatable {
    let generatedAt: Date
    let windowStart: Date?
    let windowEnd: Date?
    let plan: PlanUsage
    let api: ApiUsage
    let extra: ExtraCreditsStatus

    /// Seconds until the plan allotment resets.
    func timeUntilReset(now: Date = Date()) -> TimeInterval? {
        guard let end = windowEnd else { return nil }
        let remaining = end.timeIntervalSince(now)
        return remaining > 0 ? remaining : nil
    }

    /// An empty/idle snapshot (no active session).
    static func idle(config: AppConfig, now: Date = Date()) -> UsageSnapshot {
        UsageSnapshot(
            generatedAt: now,
            windowStart: nil,
            windowEnd: nil,
            plan: PlanUsage(usedUSD: 0, limitUSD: config.sessionLimitUSD),
            api: ApiUsage(costUSD: 0, inputTokens: 0, outputTokens: 0,
                          cacheCreationTokens: 0, cacheReadTokens: 0, costByModel: [:]),
            extra: .notInUse
        )
    }
}

enum SnapshotBuilder {
    /// Turn the active session block + config into a snapshot, including the
    /// plan→extra-credits overflow logic.
    static func make(activeBlock: SessionBlock?, config: AppConfig, now: Date = Date()) -> UsageSnapshot {
        guard let block = activeBlock else { return .idle(config: config, now: now) }

        let cost = block.cost
        let plan = PlanUsage(usedUSD: cost, limitUSD: config.sessionLimitUSD)

        var costByModel: [String: Double] = [:]
        var input = 0, output = 0, cacheCreation = 0, cacheRead = 0
        for r in block.records {
            costByModel[r.model, default: 0] += Pricing.cost(of: r)
            input += r.inputTokens
            output += r.outputTokens
            cacheCreation += r.cacheCreationTokens
            cacheRead += r.cacheReadTokens
        }
        let api = ApiUsage(costUSD: cost, inputTokens: input, outputTokens: output,
                           cacheCreationTokens: cacheCreation, cacheReadTokens: cacheRead,
                           costByModel: costByModel)

        let overflow = plan.overflowUSD
        let extra: ExtraCreditsStatus
        if overflow <= 0 {
            extra = .notInUse
        } else if config.extraCreditsEnabled {
            if let balance = config.extraCreditsBalanceUSD {
                let remaining = balance - overflow
                extra = remaining >= 0
                    ? .inUse(usedUSD: overflow, remainingUSD: remaining)
                    : .unavailable(neededUSD: overflow - balance)
            } else {
                extra = .inUse(usedUSD: overflow, remainingUSD: nil)
            }
        } else {
            extra = .unavailable(neededUSD: overflow)
        }

        return UsageSnapshot(
            generatedAt: now,
            windowStart: block.start,
            windowEnd: block.end,
            plan: plan,
            api: api,
            extra: extra
        )
    }
}
