# Brief: claudething — Claude Usage Meter for the macOS Menu Bar

## The Problem

### Definition

Claude Code users on subscription plans (Pro/Max) work against two opaque rate limits: a 5-hour rolling session window and a weekly cap. The only way to check standing is to run `/usage` inside a Claude Code session or wait until a limit is hit mid-task — at which point work stops dead. There is no ambient, glanceable view of remaining capacity, no early warning as limits approach, and no consolidated view of spend for users who also hold API keys.

Today the user discovers a limit exists by colliding with it.

### Business Benefits

- **No surprise lockouts** — see the 5-hour window and weekly limit draining before they bite, and plan heavy work (large refactors, multi-agent runs) around resets.
- **Spend visibility** — track estimated token cost per day/week/model from local transcripts, plus real API spend where an Admin API key is available.
- **Zero-friction access** — menu bar icon is always visible; no need to open a terminal or interrupt a session to check standing.
- **Behavioural insight** — metadata (per-project usage, per-model mix, session cadence) helps users decide when a task deserves Opus vs Sonnet vs Haiku.

### Stakeholders

- Claude Code power users (primary — initially the author).
- Anyone on a Pro/Max subscription running long agentic sessions.
- Teams with shared Anthropic API budgets (future cycle).

## Appetite

### Scope and Boundaries

**Cycle:** 2 weeks

Achievable in the cycle:

- macOS menu bar app (SwiftUI `MenuBarExtra`) showing an at-a-glance status icon that changes state as limits approach.
- Detail popover: 5-hour session window %, weekly limit %, reset countdowns, today/this-week estimated cost, per-model token breakdown.
- Two data sources: Claude Code local transcripts (`~/.claude/projects/**/*.jsonl`) for token/cost estimation, and the OAuth usage endpoint that backs `/usage` for authoritative limit percentages.
- Configurable warning thresholds (e.g. notify at 75% and 90%) via macOS user notifications.
- Launch-at-login toggle.

### Return on Investment

70% of the ROI comes from three stories:

1. **Menu bar icon + limit percentages with reset timers** — kills the surprise-lockout problem outright.
2. **Threshold notifications** — the user never has to look; the app tells them.
3. **Estimated spend today/this week** — the headline money number.

Deferred to future cycles: Admin API organisation cost reporting, historical charting beyond 7 days, multi-machine aggregation, Windows/Linux ports, per-project budgets.

### Guidance

Minimal viable solution is a read-only observer: parse local files, poll one endpoint, render numbers, fire notifications. No writes, no daemons beyond the app itself, no database — an in-memory model with a small JSON cache is enough. Resist building a general analytics platform; this is a fuel gauge, not a telemetry pipeline.

## Solution and Proposed Solution

### High-Level Overview

A single SwiftUI app targeting macOS 14+, living entirely in the menu bar (`LSUIElement`, no Dock icon):

- **Menu bar item** — compact icon (claw glyph) with optional percentage text; colour/state shifts at thresholds (normal → warning → critical → limited).
- **Popover window** — opens on click: gauge rows for session window and weekly limit with reset countdowns, a spend section (today / this week, estimated from transcripts), and a per-model token table. Built with Swift Charts for the small sparkline of the last 7 days.
- **Transcript reader** — watches `~/.claude/projects` for JSONL changes (FSEvents/`DispatchSource`), incrementally parses new lines, extracts token counts and model IDs, prices them against a bundled model-price table. Same approach as the `ccusage` community tool — treat estimates as estimates and label them so.
- **Limits poller** — calls the OAuth usage endpoint using the existing Claude Code credentials on the machine (read-only reuse of the local OAuth token) on a modest interval (~60 s, backing off when idle) for authoritative utilisation percentages and reset timestamps.
- **Notifier** — `UserNotifications` framework; fires once per threshold crossing per window, resets after the window resets.

Roughness is intentional: exact popover layout, icon design, and cache format are design-phase decisions.

### Integration Points

- **Claude Code local state** (`~/.claude/projects/**/*.jsonl`, OAuth credentials in Keychain/`~/.claude`) — undocumented formats, may change with Claude Code releases. Needs a tolerant parser and graceful degradation.
- **OAuth usage endpoint** — `GET https://api.anthropic.com/api/oauth/usage`, verified working ([spike findings](spike-usage-endpoint.md)). Returns both limit gauges with server-computed severity, plus **real** extra-usage-credit spend. Still undocumented — tolerant decoding required.
- **Model pricing table** — bundled static data, updateable without app release (fetch JSON from a pinned source, fall back to bundled copy).
- **macOS**: `MenuBarExtra`, `UserNotifications`, `ServiceManagement` (launch at login), FSEvents.

### Constraints

- Read-only: the app never writes to `~/.claude` or calls any mutating endpoint.
- No account credentials of its own in v1 — it reuses what Claude Code already has locally; if none found, it runs in transcript-only mode (spend estimates, no limit gauges).
- Local-only: no telemetry, no cloud component, nothing leaves the machine.
- Sandbox-friendly where possible; distribution is direct (signed + notarised .app), not App Store, because reading `~/.claude` breaks App Store sandbox rules.
- Spend figures from transcripts are **estimates** and must be labelled as such in the UI.

## Risks and What's Out of Scope

### Risks

| Risk | Impact | Mitigation |
|------|--------|------------|
| OAuth usage endpoint is undocumented and may change (spike confirmed it works — see [spike findings](spike-usage-endpoint.md)) | Limit gauges break | Tolerant decoding; degrade to transcript-only mode with a clear "limits unavailable" state |
| JSONL transcript schema changes between Claude Code releases | Spend estimates break or skew | Version-tolerant parser; skip-and-log unknown records; integration test against fixture transcripts |
| Reusing Claude Code's OAuth token could conflict with token refresh | Auth errors in Claude Code itself | Read-only token use, never trigger refresh ourselves; if token stale, show "re-auth via Claude Code" |
| Pricing table drifts from Anthropic's actual prices | Misleading spend figures | Remote-updateable price JSON with bundled fallback; show price-table date in UI |
| Polling too aggressively looks like abuse | Endpoint blocked | ≥60 s interval, exponential backoff, pause when screen locked |

### What's Out of Scope

- Anthropic Admin/Cost API integration (organisation-level real spend) — future cycle.
- Historical database / charts beyond a 7-day sparkline.
- Windows, Linux, iOS.
- Multi-account or multi-machine aggregation.
- Budget enforcement or any action-taking (killing sessions, blocking usage).
- App Store distribution.

## Design Phase

Complete — deliverables in `docs/`:

- [architecture.md](architecture.md) — component overview with embedded diagrams.
- [design.md](design.md) — detailed design: MVVM structure, domain models, service protocols, concurrency, degraded modes, testing, distribution.
- [diagrams/architecture.mmd](diagrams/architecture.mmd) / [diagrams/data-flow.mmd](diagrams/data-flow.mmd) — Mermaid sources; PNGs generated via `make diagrams`.
- Popover UI mock — interactive HTML mock (menu bar states, popover, degraded states): <https://claude.ai/code/artifact/aedf3406-9200-4399-a9a3-a3fc73f045e9>. SwiftUI preview screenshots replace this once the scaffold exists.

## Development Phase

### Initial Task List

1. ~~**Spike: verify OAuth usage endpoint**~~ — **DONE, GO** ([findings](spike-usage-endpoint.md)): endpoint confirmed, auth via Keychain token, response shape documented, real spend data available.
2. ~~Project scaffold~~ — **DONE**: xcodegen project, `MenuBarExtra` + popover per mock, `LSUIElement`, launch-at-login, MVVM skeleton with preview services, 11 unit tests green, launch verified on-screen.
3. ~~Transcript parser~~ — **DONE**: incremental JSONL reader with byte offsets, FSEvents watch, tolerant record parsing, fixture tests. Live in popover.
4. ~~Pricing engine~~ — **DONE**: bundled `model-prices.json` (per-TTL cache-write rates), per-model rollups, unknown models never guessed.
5. ~~Limits poller~~ — **DONE**: Keychain credential store, tolerant endpoint decoder, 60 s poll with exponential backoff (cap 900 s), 401 → Keychain re-read → retry → reauth-required. Live data verified in popover.
6. ~~Menu bar icon states + popover UI~~ — **DONE** (built with scaffold, task 2).
7. ~~Threshold notifications~~ — **DONE**: pure `ThresholdEvaluator`, per-window de-dup, live `UNUserNotificationCenter` delivery.
8. ~~Settings~~ — **DONE**: thresholds (steppers), launch at login, menu bar percent toggle, all `@AppStorage`. Poll interval not exposed (fixed 60 s base + backoff — not worth a setting).
9. ~~Signing, notarisation, build script~~ — **DONE**: `build.sh` (build → sign → notarise → staple → zip), `.github/workflows/release.yml` on `v*` tags. Pinned `CODE_SIGN_IDENTITY: "Developer ID Application"` (not Automatic — that silently picked an Apple Development cert, which `spctl` rejects for distribution) — also fixes the recurring Keychain-grant-needs-re-approval issue by keeping Debug and Release on one stable identity.

### Discovered Task List

(Updated during development.)

### Acceptance Criteria

- Given Claude Code is authenticated on the machine, when the app launches, then session and weekly utilisation percentages and reset countdowns appear within 10 seconds.
- Given utilisation crosses a configured threshold, when the poller observes it, then exactly one notification fires for that threshold until the window resets.
- Given new JSONL lines are written during an active session, when the watcher fires, then today's estimated spend updates within 5 seconds without re-parsing whole files.
- Given no OAuth credentials are found, when the app launches, then it runs in transcript-only mode and clearly labels limit data as unavailable.
- Given the transcript parser meets an unknown record shape, then it skips the record, logs it, and continues.

### Complexity Estimation

| Task | Size |
|------|------|
| OAuth endpoint spike | M |
| App scaffold + menu bar | S |
| Transcript parser + tests | M |
| Pricing engine | S |
| Limits poller + degraded mode | M |
| Popover UI + icon states | L |
| Notifications | S |
| Settings | S |
| Signing/notarisation | S |
