import XCTest
@testable import ClaudeMeter

final class PricingTests: XCTestCase {
    func testRateResolution() {
        XCTAssertEqual(Pricing.rate(for: "claude-opus-4-8"), Pricing.opus)
        XCTAssertEqual(Pricing.rate(for: "claude-sonnet-4-6"), Pricing.sonnet)
        XCTAssertEqual(Pricing.rate(for: "claude-haiku-4-5"), Pricing.haiku45)
        XCTAssertEqual(Pricing.rate(for: "claude-3-5-haiku-20241022"), Pricing.haiku35)
        // Unknown future models fall back to Sonnet rates.
        XCTAssertEqual(Pricing.rate(for: "claude-something-new"), Pricing.sonnet)
    }

    func testCost() {
        let record = UsageRecord(
            timestamp: Date(), model: "claude-sonnet-4-6",
            inputTokens: 1_000_000, outputTokens: 1_000_000,
            cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: nil
        )
        // 1M input * $3 + 1M output * $15 = $18.
        XCTAssertEqual(Pricing.cost(of: record), 18.0, accuracy: 0.0001)
    }
}

final class SessionBlockTests: XCTestCase {
    private func record(at offsetHours: Double, output: Int = 100_000) -> UsageRecord {
        UsageRecord(
            timestamp: Date(timeIntervalSinceReferenceDate: offsetHours * 3600),
            model: "claude-sonnet-4-6",
            inputTokens: 0, outputTokens: output,
            cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: nil
        )
    }

    func testSeparateBlocksWhenGapExceedsFiveHours() {
        let records = [record(at: 0), record(at: 1), record(at: 7)]
        let blocks = SessionBlocks.build(from: records)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0].records.count, 2)
        XCTAssertEqual(blocks[1].records.count, 1)
    }

    func testSingleBlockWithinWindow() {
        let records = [record(at: 0), record(at: 2), record(at: 4)]
        let blocks = SessionBlocks.build(from: records)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].records.count, 3)
    }

    func testActiveBlockDetection() {
        let now = Date(timeIntervalSinceReferenceDate: 3 * 3600)
        let blocks = SessionBlocks.build(from: [record(at: 0), record(at: 2)])
        XCTAssertNotNil(SessionBlocks.active(in: blocks, now: now))

        let later = Date(timeIntervalSinceReferenceDate: 10 * 3600)
        XCTAssertNil(SessionBlocks.active(in: blocks, now: later))
    }
}

final class SnapshotBuilderTests: XCTestCase {
    private func block(costUSD: Double) -> SessionBlock {
        // Sonnet output is $15/M, so N dollars == N/15 * 1M output tokens.
        let outputTokens = Int(costUSD / 15.0 * 1_000_000)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let record = UsageRecord(
            timestamp: start, model: "claude-sonnet-4-6",
            inputTokens: 0, outputTokens: outputTokens,
            cacheCreationTokens: 0, cacheReadTokens: 0, dedupKey: nil
        )
        return SessionBlock(start: start, end: start.addingTimeInterval(SessionBlocks.sessionDuration),
                            lastActivity: start, records: [record])
    }

    func testWithinPlanIsNotInUse() {
        var config = AppConfig.default
        config.sessionLimitUSD = 35
        let snap = SnapshotBuilder.make(activeBlock: block(costUSD: 10), config: config)
        XCTAssertEqual(snap.extra, .notInUse)
        XCTAssertLessThan(snap.plan.fraction, 1.0)
    }

    func testOverflowWithCreditsEnabledIsInUse() {
        var config = AppConfig.default
        config.sessionLimitUSD = 30
        config.extraCreditsEnabled = true
        config.extraCreditsBalanceUSD = 50
        let snap = SnapshotBuilder.make(activeBlock: block(costUSD: 45), config: config)
        // $15 over a $30 plan, $50 balance => in use with $35 remaining.
        guard case let .inUse(used, remaining) = snap.extra else {
            return XCTFail("expected .inUse, got \(snap.extra)")
        }
        XCTAssertEqual(used, 15, accuracy: 0.01)
        XCTAssertEqual(remaining ?? -1, 35, accuracy: 0.01)
        XCTAssertEqual(snap.plan.fraction, 1.0)
    }

    func testOverflowWithoutCreditsIsUnavailable() {
        var config = AppConfig.default
        config.sessionLimitUSD = 30
        config.extraCreditsEnabled = false
        let snap = SnapshotBuilder.make(activeBlock: block(costUSD: 45), config: config)
        guard case let .unavailable(needed) = snap.extra else {
            return XCTFail("expected .unavailable, got \(snap.extra)")
        }
        XCTAssertEqual(needed, 15, accuracy: 0.01)
    }

    func testOverflowExhaustingCreditsIsUnavailable() {
        var config = AppConfig.default
        config.sessionLimitUSD = 30
        config.extraCreditsEnabled = true
        config.extraCreditsBalanceUSD = 5
        let snap = SnapshotBuilder.make(activeBlock: block(costUSD: 45), config: config)
        // $15 over plan but only $5 of credits => unavailable, $10 short.
        guard case let .unavailable(needed) = snap.extra else {
            return XCTFail("expected .unavailable, got \(snap.extra)")
        }
        XCTAssertEqual(needed, 10, accuracy: 0.01)
    }
}

final class ParsingTests: XCTestCase {
    func testParsesAssistantUsageLine() {
        let line = """
        {"timestamp":"2026-06-13T05:00:00.000Z","requestId":"req_1","message":{"id":"msg_1","model":"claude-opus-4-8","usage":{"input_tokens":100,"output_tokens":200,"cache_creation_input_tokens":10,"cache_read_input_tokens":5}}}
        """
        let record = ClaudeCodeUsageProvider.parseLine(line)
        XCTAssertNotNil(record)
        XCTAssertEqual(record?.model, "claude-opus-4-8")
        XCTAssertEqual(record?.inputTokens, 100)
        XCTAssertEqual(record?.outputTokens, 200)
        XCTAssertEqual(record?.cacheCreationTokens, 10)
        XCTAssertEqual(record?.cacheReadTokens, 5)
        XCTAssertEqual(record?.dedupKey, "msg_1:req_1")
    }

    func testIgnoresNonUsageLines() {
        XCTAssertNil(ClaudeCodeUsageProvider.parseLine("{\"type\":\"user\",\"message\":{\"role\":\"user\"}}"))
        XCTAssertNil(ClaudeCodeUsageProvider.parseLine(""))
        XCTAssertNil(ClaudeCodeUsageProvider.parseLine("not json"))
    }

    func testIgnoresSyntheticModel() {
        let line = """
        {"timestamp":"2026-06-13T05:00:00.000Z","message":{"model":"<synthetic>","usage":{"output_tokens":5}}}
        """
        XCTAssertNil(ClaudeCodeUsageProvider.parseLine(line))
    }
}
