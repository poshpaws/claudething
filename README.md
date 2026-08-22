# claudething

[claudething.com](https://claudething.com)

macOS menu bar app that shows Claude Code, Codex, or Kiro usage at a glance. Switch providers in the popover to see Claude session/weekly limits and transcript-based spend estimates, Codex rate windows and token activity, or Kiro plan-credit usage.

Free to use. If it's useful to you:

[![Buy Me A Coffee](https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png)](https://buymeacoffee.com/6jnngb4chbz)

## Install

1. Download the latest `claudething.dmg` from [Releases](https://github.com/poshpaws/claudething/releases/latest).
2. Open the DMG, drag **claudething** into `Applications`.
3. Launch it — signed and notarised by Apple, so no Gatekeeper warning.

## Requirements

- macOS 14+
- [Claude Code](https://claude.com/claude-code) signed in on the same machine for Claude limit gauges (transcript estimates work without sign-in)
- [Codex CLI](https://developers.openai.com/codex/cli) installed and signed in for Codex usage
- [Kiro CLI](https://kiro.dev/docs/cli/installation/) installed and signed in for Kiro usage

## Privacy

Read-only: never writes to `~/.claude` and never calls a mutating usage endpoint. Claude mode reads Claude Code's login token from the Keychain and fetches usage from Anthropic. Codex and Kiro modes launch their official local protocol processes, which own their credentials and fetch account usage; claudething never reads or stores their tokens.

This is also why claudething will never be in the Mac App Store: reading another app's Keychain item and Claude Code's local transcript files requires reaching outside the App Sandbox, which the App Store doesn't allow. Direct download (above) is the only distribution channel.

See [docs/shapeup.md](docs/shapeup.md) for the brief and [docs/architecture.md](docs/architecture.md) for how it's built.

## Building from source

Requires [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate
open Claudething.xcodeproj
```

Or from the command line:

```bash
xcodebuild -project Claudething.xcodeproj -scheme claudething -destination 'platform=macOS' build
```

## Test

```bash
xcodebuild -project Claudething.xcodeproj -scheme claudething -destination 'platform=macOS' test
```

## Release

```bash
./build.sh              # build, sign, notarise, zip into dist/
./build.sh --no-notarize  # skip notarisation for local testing
```

Notarisation needs a one-time credential profile:

```bash
xcrun notarytool store-credentials claudething-notary \
  --apple-id "you@example.com" --team-id <YOUR_TEAM_ID> --password "<app-specific password>"
```

CI (`.github/workflows/release.yml`) builds and notarises automatically on `v*` tags. It expects these repo secrets: `BUILD_CERTIFICATE_BASE64` and `P12_PASSWORD` (Developer ID Application `.p12`, base64-encoded), `KEYCHAIN_PASSWORD` (any throwaway value for the CI keychain), and `APPLE_API_KEY_ID` / `APPLE_API_ISSUER` / `APPLE_API_KEY_BASE64` (an App Store Connect API key with Developer role, for `notarytool`).

## License

[MIT](LICENSE)
