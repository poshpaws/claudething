# claudething — Detailed Design

Companion to [architecture.md](architecture.md). Covers structure, types, concurrency, degraded states, and testing.

## Architecture Choice

**MVVM — fit.** Single SwiftUI scene (popover) plus settings; low state complexity; no navigation. TCA/Clean would add reducer/layer ceremony a fuel gauge doesn't need. Services are protocol-injected into one view model, so every service is fakeable in tests.

## Project Structure

```
Claudething/
├── Claudething.xcodeproj
├── Claudething/
│   ├── ClaudethingApp.swift          # @main, MenuBarExtra scene, AppContainer
│   ├── Features/
│   │   └── Usage/
│   │       ├── UsageViewModel.swift
│   │       ├── UsageState.swift    # view state + Loadable
│   │       ├── PopoverView.swift
│   │       ├── GaugeRow.swift
│   │       ├── SpendSection.swift
│   │       ├── ModelTable.swift
│   │       └── SettingsView.swift
│   ├── Domain/
│   │   ├── UsageSnapshot.swift     # decoded endpoint data
│   │   ├── SpendEstimate.swift     # transcript-derived estimates
│   │   └── Severity.swift
│   ├── Services/
│   │   ├── CredentialStore.swift
│   │   ├── LimitsPoller.swift
│   │   ├── TranscriptStore.swift
│   │   ├── PricingEngine.swift
│   │   └── Notifier.swift
│   └── Resources/
│       └── model-prices.json
└── ClaudethingTests/
    ├── Fixtures/                   # endpoint JSON + transcript JSONL fixtures
    └── …
```

## Domain Models

```swift
struct UsageSnapshot: Equatable {
    var limits: [LimitGauge]        // from limits[]
    var creditSpend: Money?         // from spend.used — REAL money
    var fetchedAt: Date
}

struct LimitGauge: Equatable, Identifiable {
    enum Kind: String { case session, weeklyAll = "weekly_all", weeklyOpus = "weekly_opus", unknown }
    var id: String                  // raw kind string — unknown kinds still render
    var kind: Kind
    var percent: Int
    var severity: Severity          // server-computed; local thresholds may escalate, never downgrade
    var resetsAt: Date
    var isActive: Bool
}

enum Severity: String, Comparable { case normal, warning, critical, limited }

struct Money: Equatable {           // spend.used: amount_minor + exponent + currency
    var amountMinor: Int
    var exponent: Int
    var currencyCode: String
}

struct SpendEstimate: Equatable {
    var todayCost: Decimal
    var last7DaysCost: Decimal
    var perModel: [ModelUsage]      // model id, input/output/cache tokens, est. cost
    var dailyCosts: [Date: Decimal] // sparkline
    var priceTableDate: Date        // shown in UI — estimates labelled with price vintage
}
```

Decoding rules (from spike): decode **only** `limits[]`, `spend.used`, `extra_usage.used_credits`; every field optional; unknown `kind` → `.unknown`, still displayed. Codenamed experimental fields ignored.

## Service Protocols

```swift
protocol CredentialStore: Sendable {
    func accessToken() throws -> String?    // nil → transcript-only mode
}

protocol UsageClient: Sendable {
    func fetchUsage(token: String) async throws -> UsageSnapshot   // throws .unauthorised on 401
}

protocol TranscriptStoring: Sendable {
    var estimates: AsyncStream<SpendEstimate> { get }
    func start() async
}

protocol Notifying {
    func evaluate(_ limits: [LimitGauge], thresholds: [Int])
}
```

Live implementations built in `AppContainer` (composition root); tests inject fakes.

## Concurrency

- `UsageViewModel` is `@MainActor @Observable`; owns one `Task` for the poll loop and one consuming the transcript `AsyncStream`. Both cancelled in `deinit`/scene teardown.
- `TranscriptStore` is an **actor**: FSEvents callback hops onto it; per-file byte offsets are actor state. Parsing is off-main by construction.
- Poll loop: `while !Task.isCancelled { fetch; sleep(interval) }`. Interval 60 s base; exponential backoff on failure (60 → 120 → 240 → cap 900 s); paused when screen locked (`NSWorkspace` notifications) or on `.limited`+inactive.
- 401 path: re-read Keychain once and retry; second 401 → `degraded(.reauthRequired)`.

## Degraded Modes

```
normal ──401 twice──▶ reauthRequired   (gauges greyed, "re-auth via Claude Code")
normal ──no keychain item──▶ transcriptOnly   (gauges hidden, estimates still live)
normal ──network fail──▶ stale   (last snapshot shown with "as of HH:mm", backoff running)
```

Each degraded state has explicit UI: never show a stale number as fresh.

## Menu Bar Icon

SF Symbol claw-like glyph + optional percent text (setting). State = worst `severity` among **active** limits:

| Severity | Rendering |
|----------|-----------|
| normal | monochrome (template) |
| warning | amber tint |
| critical | red tint |
| limited | red + slash badge, shows reset countdown in popover header |

## Notifications

- Thresholds default `[75, 90]`, user-editable.
- De-dup key: `"\(limit.id)-\(threshold)-\(resetsAt.timeIntervalSince1970)"` — one fire per threshold per window; window reset changes the key, re-arming naturally.
- Server `severity` escalation (normal→warning etc.) also fires once, same key scheme.
- Delivered via `UserNotifications`; request provisional authorisation on first run.

## Transcript Parsing

- Discover `~/.claude/projects/**/*.jsonl`; watch the root with FSEvents (coalesced, 2 s latency).
- Per-file saved byte offset; on event, seek and parse only new lines. File truncated/replaced (offset > size) → reparse file.
- Extract per record: timestamp, model id, `usage` token counts (input, output, cache read/write). Unknown shape → skip + log counter.
- Rollups: per-day per-model token totals → priced by `PricingEngine`. Cache (offsets + rollups) persisted as JSON to Application Support; corrupt cache → delete and rebuild (cold parse is acceptable: seconds, not minutes).

## Pricing

- `model-prices.json` bundled: model id → per-MTok rates (input, output, cache read, cache write) + `asOf` date.
- Optional remote refresh from a pinned URL (fail-soft to bundled copy).
- Unknown model id → tokens shown, cost row "—" (never guess a price).
- All estimate figures rendered with an "estimated" label and price-table date.

## Settings

`@AppStorage`-backed: thresholds, poll interval (min 60 s), show-percent-in-menu-bar, launch at login (`SMAppService.mainApp`).

## Distribution

- `LSUIElement = YES` (no Dock icon). App Sandbox **off** (reads `~/.claude` + another app's Keychain item — first Keychain read triggers the system permission prompt; user clicks "Always Allow" once).
- Hardened runtime, Developer ID signed, notarised. `build.sh` + GitHub Actions on `v*` tags (same pattern as existing extension repo).

## Testing Strategy

- **UsageViewModel**: fakes for all four protocols; assert state transitions — snapshot merge, degraded transitions (401→reauth, no-creds→transcriptOnly), threshold evaluation calls. Success/failure/cancellation per MVVM checklist.
- **Endpoint decoding**: fixtures — spike response verbatim; variant with nulls flipped + unknown keys/kinds injected; malformed JSON.
- **TranscriptStore**: fixture JSONL in temp dir — incremental append, truncation, unknown records, multi-file.
- **Notifier**: de-dup — same threshold twice = one fire; window reset re-arms.
- **PricingEngine**: known model maths; unknown model → nil cost.
- No network/Keychain in unit tests; one manual smoke checklist for live poll + notification.

## PR Review Checklist (MVVM-adapted)

- Views bind to `UsageViewModel` state only; no service calls from views.
- Dependencies injected via protocols; no singletons in the view model.
- Poll/stream tasks have explicit cancellation; no stale overwrite of newer snapshots.
- Decoders tolerant: all fields optional, unknown enums mapped, no `try!`.
- Estimates always labelled; real spend and estimates never summed together.
- No writes outside Application Support; nothing sent anywhere except `api.anthropic.com`.
