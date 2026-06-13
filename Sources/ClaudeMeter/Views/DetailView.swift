import SwiftUI

/// The panel shown when the user clicks the menu-bar gauge. The gauge tracks the
/// plan; this view exposes the full picture: the session window, the plan
/// allotment, the raw API usage, and the extra-credits state.
struct DetailView: View {
    @ObservedObject var viewModel: UsageViewModel
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            planSection
            Divider()
            apiSection
            Divider()
            extraCreditsSection
            Divider()
            controls
        }
        .padding(16)
        .frame(width: 320)
        .onReceive(ticker) { now = $0 }
    }

    // MARK: - Header

    private var header: some View {
        let snapshot = viewModel.snapshot
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(nsImage: viewModel.gaugeImage)
                Text("Claude Meter").font(.headline)
                Spacer()
                Text(viewModel.config.plan.displayName)
                    .font(.caption)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
            }
            if snapshot.windowStart != nil, let remaining = snapshot.timeUntilReset(now: now) {
                Label("Session resets in \(Format.duration(remaining))", systemImage: "clock")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Label("No active session", systemImage: "moon.zzz")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Plan

    private var planSection: some View {
        let plan = viewModel.snapshot.plan
        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Plan (this session)")
            ProgressView(value: plan.fraction) {
                HStack {
                    Text("\(Format.usd(plan.usedUSD)) / \(Format.usd(plan.limitUSD))")
                    Spacer()
                    Text("\(Int((plan.fraction * 100).rounded()))%")
                        .foregroundStyle(.secondary)
                }
                .font(.callout.monospacedDigit())
            }
            .tint(planTint)
        }
    }

    private var planTint: Color {
        switch GaugeState.from(snapshot: viewModel.snapshot) {
        case .withinPlan:
            let f = viewModel.snapshot.plan.fraction
            return f < 0.7 ? .green : (f < 0.9 ? .yellow : .orange)
        case .extraCreditsActive:      return .purple
        case .extraCreditsUnavailable: return .red
        }
    }

    // MARK: - API

    private var apiSection: some View {
        let api = viewModel.snapshot.api
        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle("API usage (measured)")
            row("Total value", Format.usd(api.costUSD))
            row("Input", Format.tokens(api.inputTokens))
            row("Output", Format.tokens(api.outputTokens))
            row("Cache write", Format.tokens(api.cacheCreationTokens))
            row("Cache read", Format.tokens(api.cacheReadTokens))
            if !api.costByModel.isEmpty {
                Divider().padding(.vertical, 2)
                ForEach(api.costByModel.sorted { $0.value > $1.value }, id: \.key) { model, cost in
                    row(Format.shortModel(model), Format.usd(cost), secondary: true)
                }
            }
        }
    }

    // MARK: - Extra credits

    private var extraCreditsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Extra credits")
            extraCreditsContent
        }
    }

    @ViewBuilder
    private var extraCreditsContent: some View {
        switch viewModel.snapshot.extra {
        case .notInUse:
            Label {
                Text(viewModel.config.extraCreditsEnabled
                     ? "Enabled — not in use"
                     : "Not in use")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            .font(.callout)

        case let .inUse(usedUSD, remainingUSD):
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text("In use").bold()
                } icon: {
                    Image(systemName: "plus.circle.fill").foregroundStyle(.purple)
                }
                .font(.callout)
                row("Spent beyond plan", Format.usd(usedUSD), secondary: true)
                if let remainingUSD {
                    row("Remaining balance", Format.usd(remainingUSD), secondary: true)
                } else {
                    row("Remaining balance", "unknown", secondary: true)
                }
            }

        case let .unavailable(neededUSD):
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(viewModel.config.extraCreditsEnabled
                         ? "Exhausted"
                         : "Unavailable").bold()
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                .font(.callout)
                row("Over plan by", Format.usd(neededUSD), secondary: true)
                Text(viewModel.config.extraCreditsEnabled
                     ? "Extra-credit balance is used up; usage is blocked until reset."
                     : "Enable extra credits to keep going past the plan limit.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Plan", selection: planBinding) {
                ForEach(Plan.allCases) { plan in
                    Text(plan.displayName).tag(plan)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Extra credits enabled", isOn: extraEnabledBinding)
                .font(.callout)

            HStack {
                Button {
                    viewModel.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Spacer()
                Button {
                    NSWorkspace.shared.open(ConfigStore.shared.directory)
                } label: {
                    Label("Config", systemImage: "folder")
                }
                Button(role: .destructive) {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("Quit", systemImage: "power")
                }
            }
            .buttonStyle(.borderless)

            if let error = viewModel.lastError {
                Text(error).font(.caption2).foregroundStyle(.red)
            }
        }
    }

    // MARK: - Bindings

    private var planBinding: Binding<Plan> {
        Binding(
            get: { viewModel.config.plan },
            set: { newPlan in
                var config = viewModel.config
                config.plan = newPlan
                if newPlan != .custom {
                    config.sessionLimitUSD = newPlan.defaultSessionLimitUSD
                }
                viewModel.config = config
            }
        )
    }

    private var extraEnabledBinding: Binding<Bool> {
        Binding(
            get: { viewModel.config.extraCreditsEnabled },
            set: { viewModel.config.extraCreditsEnabled = $0 }
        )
    }

    // MARK: - Small helpers

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func row(_ label: String, _ value: String, secondary: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(secondary ? .secondary : .primary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(secondary ? .secondary : .primary)
        }
        .font(secondary ? .caption : .callout)
    }
}
