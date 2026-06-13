import Foundation

/// A source of normalized usage records.
///
/// v1 ships `ClaudeCodeUsageProvider` (reads Claude Code's local logs). Future
/// versions can add providers for the Anthropic Admin API or other tools without
/// touching the UI — they just have to return `UsageRecord`s.
protocol UsageProvider {
    /// Human-readable name for the detailed view.
    var displayName: String { get }
    /// Fetch all usage records the provider currently knows about.
    func fetchRecords() throws -> [UsageRecord]
}
