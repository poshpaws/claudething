# claudething — Architecture Overview

macOS menu bar app (SwiftUI, macOS 14+) that surfaces Claude Code usage limits, spend, and token metadata. Read-only observer: it never writes to `~/.claude`, never calls a mutating endpoint, and nothing leaves the machine.

Detailed design: [design.md](design.md) · Brief: [shapeup.md](shapeup.md) · Endpoint spike: [spike-usage-endpoint.md](spike-usage-endpoint.md)

## Components

![Component architecture](diagrams/architecture.png)

> Source: [diagrams/architecture.mmd](diagrams/architecture.mmd) — regenerate with `make diagrams` (run in `docs/`)

| Component | Responsibility |
|-----------|----------------|
| `MenuBarExtra` icon | Always-visible claw glyph; tint/badge driven by worst active limit severity (normal / warning / critical / limited) |
| Popover view | Gauges for session + weekly limits with reset countdowns, real credit spend, estimated token cost, per-model table, 7-day sparkline |
| `UsageViewModel` | Single `@MainActor @Observable` source of truth; merges poller snapshots and transcript estimates into view state |
| `LimitsPoller` | Polls `GET /api/oauth/usage` (~60 s, backoff when idle/locked); parses `limits[]` + `spend` tolerantly |
| `CredentialStore` | Reads Claude Code's OAuth token from the login Keychain (`Claude Code-credentials`); read-only, re-reads on 401 |
| `TranscriptStore` | FSEvents watch on `~/.claude/projects`; incremental JSONL parse from saved per-file offsets; emits token counts per model/day |
| `PricingEngine` | Prices token counts against bundled price table (remote-refreshable); output labelled as estimate |
| `Notifier` | `UserNotifications`; fires once per threshold crossing per limit window, resets when the window resets |

## Data Flow

![Data flow](diagrams/data-flow.png)

> Source: [diagrams/data-flow.mmd](diagrams/data-flow.mmd) — regenerate with `make diagrams` (run in `docs/`)

Three flows:

1. **Launch / poll** — poller reads token from Keychain, hits the usage endpoint, publishes a `UsageSnapshot`; view model evaluates thresholds and asks the notifier to fire if crossed.
2. **Live session** — FSEvents reports JSONL appends; parser resumes from saved byte offset, prices new tokens, publishes updated `SpendEstimate`.
3. **Token expiry** — on 401 the poller re-reads the Keychain (Claude Code refreshes the token itself); if still stale, the app degrades to transcript-only mode with a "re-auth via Claude Code" notice.

## Key Decisions

- **MVVM** (single view model, protocol-injected services) — one scene, no navigation; anything heavier is ceremony. See [design.md](design.md).
- **No sandbox** — needs `~/.claude` reads and another app's Keychain item; distribution is direct signed + notarised `.app`, not App Store.
- **Tolerant decoding everywhere** — both the endpoint and transcript schemas are undocumented and churn; unknown fields ignored, unknown records skipped and logged.
- **No database** — in-memory model plus a small JSON cache (parse offsets + daily rollups) in `~/Library/Application Support/claudething/`.
