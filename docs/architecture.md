# claudething — Architecture Overview

macOS menu bar app (SwiftUI, macOS 14+) that surfaces Claude Code, Codex, and Kiro usage. It is a read-only observer: Claude mode never writes to `~/.claude`, while Codex and Kiro delegate authentication and network access to their official local protocol processes.

Detailed design: [design.md](design.md) · Brief: [shapeup.md](shapeup.md) · Endpoint spike: [spike-usage-endpoint.md](spike-usage-endpoint.md)

## Components

![Component architecture](diagrams/architecture.png)

> Source: [diagrams/architecture.mmd](diagrams/architecture.mmd) — regenerate with `make diagrams` (run in `docs/`)

| Component | Responsibility |
|-----------|----------------|
| `MenuBarExtra` icon | Provider-specific glyph; tint driven by worst active limit severity (normal / warning / critical / limited) |
| Popover view | Provider switch plus Claude limit/spend, Codex rate-window/activity, or Kiro plan-credit views |
| `UsageViewModel` | Single `@MainActor @Observable` source of truth; selects a provider client and merges snapshots into view state |
| `LimitsPoller` | Polls `GET /api/oauth/usage` (~60 s, backoff when idle/locked); parses `limits[]` + `spend` tolerantly |
| `LiveCodexUsageClient` | Maintains a JSON-RPC session with `codex app-server --stdio`; reads account rate limits and token usage without handling credentials |
| `LiveKiroUsageClient` | Maintains an ACP JSON-RPC session with `kiro-cli acp`; executes the structured usage command without handling credentials |
| `CredentialStore` | Reads Claude Code's OAuth token from the login Keychain (`Claude Code-credentials`); read-only, re-reads on 401 |
| `TranscriptStore` | FSEvents watch on `~/.claude/projects`; incremental JSONL parse from saved per-file offsets; emits token counts per model/day |
| `PricingEngine` | Prices token counts against bundled price table (remote-refreshable); output labelled as estimate |
| `Notifier` | `UserNotifications`; fires once per threshold crossing per limit window, resets when the window resets |

## Data Flow

![Data flow](diagrams/data-flow.png)

> Source: [diagrams/data-flow.mmd](diagrams/data-flow.mmd) — regenerate with `make diagrams` (run in `docs/`)

Five flows:

1. **Launch / poll** — poller reads token from Keychain, hits the usage endpoint, publishes a `UsageSnapshot`; view model evaluates thresholds and asks the notifier to fire if crossed.
2. **Live session** — FSEvents reports JSONL appends; parser resumes from saved byte offset, prices new tokens, publishes updated `SpendEstimate`.
3. **Token expiry** — on 401 the poller re-reads the Keychain (Claude Code refreshes the token itself); if still stale, the app degrades to transcript-only mode with a "re-auth via Claude Code" notice.
4. **Codex poll** — the app starts the local Codex app-server, completes its initialization handshake, and requests account, rate-limit, and usage snapshots. Codex owns credential storage and refresh.
5. **Kiro poll** — the app starts Kiro ACP, creates one lightweight session for the app run, and executes the structured usage command. Kiro returns plan credits and the billing reset date while owning credential storage and refresh.

## Key Decisions

- **MVVM** (single view model, protocol-injected services) — one scene, no navigation; anything heavier is ceremony. See [design.md](design.md).
- **No sandbox** — needs `~/.claude` reads and another app's Keychain item; distribution is direct signed + notarised `.app`, not App Store.
- **Tolerant decoding everywhere** — provider and transcript schemas can evolve; unknown fields are ignored and unknown transcript records are skipped and logged.
- **No database** — in-memory model plus a small JSON cache (parse offsets + daily rollups) in `~/Library/Application Support/claudething/`.
