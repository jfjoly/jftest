import Foundation

/// Subscription tiers. Each carries an *estimated* dollar value of usage allowed
/// per 5-hour session window — Anthropic doesn't publish exact caps, so these are
/// tunable starting points the user can override.
enum Plan: String, Codable, CaseIterable, Identifiable {
    case pro
    case max5x
    case max20x
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pro:    return "Pro"
        case .max5x:  return "Max 5×"
        case .max20x: return "Max 20×"
        case .custom: return "Custom"
        }
    }

    /// Default per-session ($/5h) allotment estimate.
    var defaultSessionLimitUSD: Double {
        switch self {
        case .pro:    return 7.0
        case .max5x:  return 35.0
        case .max20x: return 140.0
        case .custom: return 35.0
        }
    }
}

/// Persisted user configuration. Lives at
/// `~/.config/claude-meter/config.json` and is created with defaults on first run.
struct AppConfig: Codable, Equatable {
    var plan: Plan
    /// Dollar value of usage allowed per 5-hour window before the plan is "full".
    var sessionLimitUSD: Double
    /// Whether the user has opted into paid overflow (extra credits) once the
    /// plan allotment is exhausted.
    var extraCreditsEnabled: Bool
    /// Remaining extra-credit balance in USD. `nil` means unknown/unlimited.
    var extraCreditsBalanceUSD: Double?
    /// Polling interval in seconds.
    var refreshSeconds: Int

    static let `default` = AppConfig(
        plan: .max5x,
        sessionLimitUSD: Plan.max5x.defaultSessionLimitUSD,
        extraCreditsEnabled: false,
        extraCreditsBalanceUSD: nil,
        refreshSeconds: 30
    )
}

/// Loads and saves `AppConfig`, tolerating a missing or partial file.
struct ConfigStore {
    static let shared = ConfigStore()

    var directory: URL {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("claude-meter", isDirectory: true)
        return base
    }

    var fileURL: URL { directory.appendingPathComponent("config.json") }

    func load() -> AppConfig {
        guard let data = try? Data(contentsOf: fileURL),
              let config = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            let fresh = AppConfig.default
            try? save(fresh)
            return fresh
        }
        return config
    }

    func save(_ config: AppConfig) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: fileURL, options: .atomic)
    }
}
