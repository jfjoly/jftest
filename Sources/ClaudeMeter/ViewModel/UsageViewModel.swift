import AppKit
import Combine
import SwiftUI

/// Owns the polling loop, the current snapshot, and everything the views bind
/// to. Refreshes off the main thread, publishes on the main thread.
@MainActor
final class UsageViewModel: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot
    @Published private(set) var gaugeImage: NSImage
    @Published private(set) var lastError: String?
    @Published var config: AppConfig {
        didSet {
            guard config != oldValue else { return }
            try? ConfigStore.shared.save(config)
            restartTimer()
            refresh()
        }
    }

    let provider: UsageProvider
    private var timer: Timer?

    init(provider: UsageProvider = ClaudeCodeUsageProvider(),
         config: AppConfig = ConfigStore.shared.load()) {
        self.provider = provider
        self.config = config
        self.snapshot = .idle(config: config)
        self.gaugeImage = GaugeRenderer.image(fraction: 0, state: .withinPlan)
        restartTimer()
        refresh()
    }

    // MARK: - Derived display values

    var percentText: String {
        let pct = Int((snapshot.plan.fraction * 100).rounded())
        return "\(pct)%"
    }

    var menuBarStateSymbol: String? {
        switch snapshot.extra {
        case .notInUse:    return nil
        case .inUse:       return "plus.circle.fill"
        case .unavailable: return "exclamationmark.triangle.fill"
        }
    }

    // MARK: - Refresh

    func refresh() {
        let provider = self.provider
        let config = self.config
        Task.detached(priority: .utility) {
            do {
                let records = try provider.fetchRecords()
                let blocks = SessionBlocks.build(from: records)
                let active = SessionBlocks.active(in: blocks)
                let snapshot = SnapshotBuilder.make(activeBlock: active, config: config)
                await self.apply(snapshot: snapshot, error: nil)
            } catch {
                await self.apply(snapshot: nil, error: error.localizedDescription)
            }
        }
    }

    private func apply(snapshot: UsageSnapshot?, error: String?) {
        if let snapshot {
            self.snapshot = snapshot
            self.gaugeImage = GaugeRenderer.image(
                fraction: snapshot.plan.fraction,
                state: .from(snapshot: snapshot)
            )
        }
        self.lastError = error
    }

    private func restartTimer() {
        timer?.invalidate()
        let interval = TimeInterval(max(5, config.refreshSeconds))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
