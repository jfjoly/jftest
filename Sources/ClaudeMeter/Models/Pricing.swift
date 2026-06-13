import Foundation

/// Per-million-token rates in USD for one model family.
struct ModelRate: Equatable {
    let input: Double
    let output: Double
    let cacheWrite: Double
    let cacheRead: Double
}

/// Maps Claude model identifiers to rates and turns token counts into a dollar
/// value. The dollar value is the common currency the meter uses to compare
/// plan allotment, raw API usage, and extra credits.
///
/// Rates are approximate list prices and are intentionally easy to update; they
/// are documented as estimates in the README.
enum Pricing {
    // USD per 1M tokens.
    static let opus   = ModelRate(input: 15.0, output: 75.0, cacheWrite: 18.75, cacheRead: 1.50)
    static let sonnet = ModelRate(input:  3.0, output: 15.0, cacheWrite:  3.75, cacheRead: 0.30)
    static let haiku45 = ModelRate(input: 1.0, output:  5.0, cacheWrite:  1.25, cacheRead: 0.10)
    static let haiku35 = ModelRate(input: 0.8, output:  4.0, cacheWrite:  1.00, cacheRead: 0.08)

    /// Resolve a rate from a model id like `claude-opus-4-8`, `claude-sonnet-4-6`,
    /// `claude-haiku-4-5`, or `claude-3-5-haiku-20241022`.
    static func rate(for model: String) -> ModelRate {
        let m = model.lowercased()
        if m.contains("opus") { return opus }
        if m.contains("haiku") {
            // Distinguish the older 3.5 Haiku from 4.x Haiku.
            if m.contains("3-5") || m.contains("3.5") { return haiku35 }
            return haiku45
        }
        // Sonnet is the sensible default for unknown/new Claude models.
        return sonnet
    }

    /// Dollar value of a single usage record.
    static func cost(of r: UsageRecord) -> Double {
        let rate = rate(for: r.model)
        return Double(r.inputTokens)        / 1_000_000.0 * rate.input
             + Double(r.outputTokens)       / 1_000_000.0 * rate.output
             + Double(r.cacheCreationTokens) / 1_000_000.0 * rate.cacheWrite
             + Double(r.cacheReadTokens)     / 1_000_000.0 * rate.cacheRead
    }

    /// Dollar value of a collection of records.
    static func cost(of records: [UsageRecord]) -> Double {
        records.reduce(0) { $0 + cost(of: $1) }
    }
}
