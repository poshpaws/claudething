# claudething

macOS menu bar app that shows Claude Code usage limits, spend, and token metadata at a glance — session and weekly gauges from Anthropic's usage endpoint, plus per-model spend estimates parsed from local Claude Code transcripts.

Free to use. If it's useful to you:

[![Buy Me A Coffee](https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png)](https://buymeacoffee.com/6jnngb4chbz)

## Install

1. Download the latest `claudething.dmg` from [Releases](https://github.com/poshpaws/claudething/releases/latest).
2. Open the DMG, drag **claudething** into `Applications`.
3. Launch it — signed and notarised by Apple, so no Gatekeeper warning.

## Requirements

- macOS 14+
- [Claude Code](https://claude.com/claude-code) signed in on the same machine (for live limit gauges — the app still shows transcript-based spend estimates without it)

## Privacy

Read-only: never writes to `~/.claude`, never calls a mutating endpoint. Nothing leaves the machine except the one authenticated read to `api.anthropic.com` to fetch your own usage data. Reads Claude Code's login token from the Keychain — macOS will ask you to approve this once.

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
