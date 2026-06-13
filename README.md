# Claude Meter

A macOS menu-bar app — in the spirit of [MenuMeters](https://github.com/yujitach/MenuMeters) — that keeps your Claude consumption permanently in view.

A small **gauge** sits in the menu bar showing your current **session situation** against your **plan**. Click it to open a **detailed view** with your measured **API usage** and your **extra-credits** status.

> **v1 is Claude-first.** The architecture is provider-agnostic (`UsageProvider`), so later versions can generalize to other tools/services. The goal right now is to make it genuinely useful for Claude.

## What the gauge shows

- **Always visible:** a semicircular gauge + a percentage, reporting plan usage in the **current 5-hour session window**.
- **Within plan:** the arc fills green → amber as you approach the limit.
- **Extra credits in use:** the arc is **full and purple** with a **`+`** badge — you've passed the plan allotment and are paying out of extra credits.
- **No extra credits available:** the arc is **full and red** with a **`!`** badge — you're over the plan and either haven't enabled extra credits or have exhausted them.

The **detailed view** breaks this down further: the session reset countdown, the plan progress bar, the measured **API usage** (dollar value + token breakdown, by model), and the **extra-credits** state.

## Where the data comes from

> ⚠️ **Important — this reads Claude Code usage only.**
> The numbers are reconstructed from **Claude Code's local logs**
> (`~/.claude/projects/**/*.jsonl`, or `~/.config/claude` / `$CLAUDE_CONFIG_DIR`) —
> the same data [`ccusage`](https://github.com/ryoppippi/ccusage) reads. Each
> assistant turn records its model and token usage, which we group into
> Claude's rolling 5-hour windows and price into a dollar value.
>
> **Usage from claude.ai on the web, the desktop app, or mobile is _not_
> captured** — that activity lives server-side and is never written to a local
> log, and there is no public subscription-usage API to read it from. If you
> split your work between Claude Code and the web, the gauge will undercount,
> because your plan limit is shared across all of them but the meter only
> sees Code.
>
> **Plan limits are estimates.** Anthropic doesn't publish exact per-session
> caps, so each plan tier ships with a tunable dollar estimate you can override.

A future provider could close the web gap (e.g. an official usage API if/when one exists, or the Anthropic Admin API for org-level API spend). See _Roadmap_.

## Configuration

Created on first run at `~/.config/claude-meter/config.json`:

```json
{
  "plan": "max5x",
  "sessionLimitUSD": 35,
  "extraCreditsEnabled": false,
  "extraCreditsBalanceUSD": null,
  "refreshSeconds": 30
}
```

- `plan` — `pro`, `max5x`, `max20x`, or `custom`.
- `sessionLimitUSD` — dollar value of usage allowed per 5-hour window (the gauge's full mark).
- `extraCreditsEnabled` — whether paid overflow past the plan limit is on.
- `extraCreditsBalanceUSD` — remaining extra-credit balance (`null` = unknown/unlimited).
- `refreshSeconds` — poll interval.

You can also change the plan and toggle extra credits from the detailed view.

## Build & run

Requires macOS 13+ and a Swift toolchain (Xcode 15+).

```bash
swift run        # launches the menu-bar app (no dock icon)
swift test       # runs the unit tests
```

To package a distributable `.app` bundle, wrap the built binary with an
`Info.plist` containing `LSUIElement = true` (a helper script will come later).

## Architecture

```
UsageProvider (protocol)
  └─ ClaudeCodeUsageProvider   parses ~/.claude/**/*.jsonl → [UsageRecord]
SessionBlocks                  groups records into 5-hour windows
Pricing                        tokens → USD per model
SnapshotBuilder                active window + config → UsageSnapshot
                                 (plan / api / extra-credits states)
UsageViewModel                 polls, publishes snapshot + gauge image
GaugeRenderer                  draws the menu-bar arc gauge
DetailView                     the click-to-open panel
```

Swapping in a new data source means writing one `UsageProvider`; nothing else changes.

## Roadmap

- [ ] Capture web/desktop/mobile usage (needs an official usage API).
- [ ] Optional Anthropic Admin API provider for org-level API spend.
- [ ] Per-model and historical charts.
- [ ] Generalize beyond Claude to other providers/tools.
- [ ] `.app` packaging + login-item support.
