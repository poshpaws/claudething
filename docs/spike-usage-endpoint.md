# Spike: OAuth Usage Endpoint — Findings

**Date:** 2026-07-21 · **Verdict: GO** — endpoint works with locally stored Claude Code credentials.

## Credential Source

macOS Keychain generic password, service **`Claude Code-credentials`** (login keychain). Value is JSON:

```json
{
  "claudeAiOauth": {
    "accessToken": "…",
    "refreshToken": "…",
    "expiresAt": 1784069730331,
    "refreshTokenExpiresAt": …,
    "scopes": ["user:file_upload", "user:inference", "user:mcp_servers", "user:profile", "user:sessions:claude_code"],
    "subscriptionType": "…",
    "rateLimitTier": "…"
  }
}
```

- `expiresAt` is epoch **milliseconds**. Observed access token lifetime: hours (expires same day) — the app must handle expiry by re-reading the Keychain (Claude Code refreshes it), **never** refreshing the token itself.
- Read via Security framework (`SecItemCopyMatching`) in Swift; first read triggers a one-time Keychain permission prompt naming the app.

## Request

```
GET https://api.anthropic.com/api/oauth/usage
Authorization: Bearer <accessToken>
anthropic-beta: oauth-2025-04-20
Content-Type: application/json
```

Confirmed against Claude Code CLI v2.1.206 (endpoint path and beta header extracted from the binary).

## Response (observed, HTTP 200)

```json
{
  "five_hour":  { "utilization": 66.0, "resets_at": "2026-07-21T16:50:00.002468+00:00",
                  "limit_dollars": null, "used_dollars": null, "remaining_dollars": null },
  "seven_day":  { "utilization": 31.0, "resets_at": "2026-07-25T10:00:00.002491+00:00", "…": null },
  "seven_day_opus": null,
  "seven_day_sonnet": null,
  "limits": [
    { "kind": "session",    "group": "session", "percent": 66, "severity": "normal",
      "resets_at": "2026-07-21T16:50:00.002468+00:00", "scope": null, "is_active": true },
    { "kind": "weekly_all", "group": "weekly",  "percent": 31, "severity": "normal",
      "resets_at": "2026-07-25T10:00:00.002491+00:00", "scope": null, "is_active": false }
  ],
  "extra_usage": { "is_enabled": true, "monthly_limit": null, "used_credits": 3242.0,
                   "currency": "GBP", "decimal_places": 2, "…": null },
  "spend": { "used": { "amount_minor": 3242, "currency": "GBP", "exponent": 2 },
             "limit": null, "percent": 0, "severity": "normal", "enabled": true,
             "can_purchase_credits": false, "can_toggle": false, "…": null },
  "member_dashboard_available": false
}
```

(Several nulled experimental keys omitted: `seven_day_oauth_apps`, `seven_day_cowork`, `tangelo`, `iguana_necktie`, etc. — codenamed fields, ignore.)

## Key Findings

1. **Both limit gauges available**: `limits[]` is the stable-looking normalised form — `kind` (`session` / `weekly_all`), `percent`, `resets_at` (ISO 8601 with offset), `is_active`, and a server-computed **`severity`** (`normal` observed; presumably `warning`/`critical` exist). Prefer `limits[]` over the top-level `five_hour`/`seven_day` duplicates; the app can reuse server severity rather than inventing thresholds — keep local thresholds as an override.
2. **Real spend, not just estimates**: `spend.used` is actual extra-usage-credit spend as minor units + exponent (observed: 3242/2 GBP = £32.42). Brief assumed spend would be transcript-estimate-only; the popover can show real credit spend **plus** transcript-based token-cost estimates. Model-mix breakdown still needs transcripts.
3. **Per-model weekly caps have dedicated fields** (`seven_day_opus`, `seven_day_sonnet`) — null on this account, but decode them optionally.
4. **Tolerant decoding is mandatory**: response is littered with experimental/codename fields that will churn. Decode only what we use; everything optional.

## Risks Updated

- "Endpoint may not work" — retired. Residual risk: undocumented, shape may still change (tolerant decoder mitigates).
- New certainty: access token is short-lived; poller must re-read Keychain on 401 and surface "re-auth via Claude Code" only when the refresh token is also stale.

## Implications for Task List

- Task 5 (limits poller): parse `limits[]` + `spend`; re-read Keychain on 401.
- Task 6 (popover UI): add real spend row (extra usage credits) alongside estimated token cost.
- Fixture for tests: response above, plus a variant with nulls flipped and unknown keys added.
