import Foundation

/// Reads Claude Code's local conversation logs and extracts token usage.
///
/// Claude Code writes newline-delimited JSON (`*.jsonl`) under its config
/// directory. Each assistant turn carries a `message.usage` object and a
/// `message.model`. We parse those, de-duplicate across files, and hand back
/// normalized `UsageRecord`s. This is the same data `ccusage` consumes.
struct ClaudeCodeUsageProvider: UsageProvider {
    let displayName = "Claude Code"

    /// Search roots, in priority order. Mirrors Claude Code's own resolution:
    /// `CLAUDE_CONFIG_DIR` (comma-separated) wins, then the modern
    /// `~/.config/claude`, then the legacy `~/.claude`.
    static func defaultSearchRoots() -> [URL] {
        var roots: [URL] = []
        let home = FileManager.default.homeDirectoryForCurrentUser

        if let env = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !env.isEmpty {
            for part in env.split(separator: ",") {
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                roots.append(URL(fileURLWithPath: trimmed)
                    .appendingPathComponent("projects", isDirectory: true))
            }
        }
        roots.append(home.appendingPathComponent(".config/claude/projects", isDirectory: true))
        roots.append(home.appendingPathComponent(".claude/projects", isDirectory: true))
        return roots
    }

    let searchRoots: [URL]

    init(searchRoots: [URL] = ClaudeCodeUsageProvider.defaultSearchRoots()) {
        self.searchRoots = searchRoots
    }

    func fetchRecords() throws -> [UsageRecord] {
        var seen = Set<String>()
        var records: [UsageRecord] = []

        for root in searchRoots {
            for file in jsonlFiles(under: root) {
                guard let contents = try? String(contentsOf: file, encoding: .utf8) else { continue }
                contents.enumerateLines { line, _ in
                    guard let record = Self.parseLine(line) else { return }
                    if let key = record.dedupKey {
                        guard seen.insert(key).inserted else { return }
                    }
                    records.append(record)
                }
            }
        }
        return records
    }

    // MARK: - File discovery

    private func jsonlFiles(under root: URL) -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [] }
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            files.append(url)
        }
        return files
    }

    // MARK: - Parsing

    /// Parse one JSONL line into a record, or `nil` if it carries no usage.
    /// Uses `JSONSerialization` so unexpected/changing schema fields don't throw.
    static func parseLine(_ line: String) -> UsageRecord? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }

        guard let message = root["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any] else {
            return nil
        }

        let input  = intValue(usage["input_tokens"])
        let output = intValue(usage["output_tokens"])
        let cacheCreation = intValue(usage["cache_creation_input_tokens"])
        let cacheRead     = intValue(usage["cache_read_input_tokens"])

        // Skip records with no meaningful usage.
        if input == 0 && output == 0 && cacheCreation == 0 && cacheRead == 0 {
            return nil
        }

        let model = (message["model"] as? String) ?? (root["model"] as? String) ?? "unknown"
        // Synthetic/no-op model rows aren't real spend.
        if model == "<synthetic>" { return nil }

        let timestamp = parseTimestamp(root["timestamp"]) ?? .distantPast

        // De-dup on the message id + request id, matching ccusage's approach.
        let messageId = (message["id"] as? String) ?? (root["uuid"] as? String)
        let requestId = root["requestId"] as? String
        let dedupKey: String?
        if let messageId, let requestId {
            dedupKey = "\(messageId):\(requestId)"
        } else {
            dedupKey = messageId
        }

        return UsageRecord(
            timestamp: timestamp,
            model: model,
            inputTokens: input,
            outputTokens: output,
            cacheCreationTokens: cacheCreation,
            cacheReadTokens: cacheRead,
            dedupKey: dedupKey
        )
    }

    private static func intValue(_ any: Any?) -> Int {
        if let i = any as? Int { return i }
        if let d = any as? Double { return Int(d) }
        if let s = any as? String, let i = Int(s) { return i }
        return 0
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseTimestamp(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return isoFractional.date(from: s) ?? isoPlain.date(from: s)
    }
}
