import Foundation

/// A single, provider-agnostic usage event.
///
/// Concrete providers (Claude Code logs today, the Anthropic Admin API or a
/// generalized provider tomorrow) normalize their raw data into these records
/// so the rest of the app never has to care where the numbers came from.
struct UsageRecord: Equatable {
    let timestamp: Date
    let model: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheCreationTokens: Int
    let cacheReadTokens: Int

    /// Stable identity used to de-duplicate records that appear in more than one
    /// log file (Claude Code can write the same assistant message into multiple
    /// session files). `nil` means "cannot be de-duplicated", so it is always kept.
    let dedupKey: String?

    /// Tokens that count toward the user-visible token total (excludes cache reads,
    /// which are cheap and would otherwise dwarf the real numbers).
    var billableTokens: Int {
        inputTokens + outputTokens + cacheCreationTokens
    }
}
