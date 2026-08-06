# Repository Guidelines

## Project Structure & Module Organization

`Claudething/` contains the Swift 6 macOS application. Keep core value types in `Domain/`, external I/O and protocol-backed dependencies in `Services/`, and SwiftUI/MVVM code in `Features/Usage/`. `AppContainer.swift` wires dependencies, while `Resources/model-prices.json` supplies bundled pricing data. Unit tests live in `ClaudethingTests/` and generally mirror behavior rather than source folders. Architecture notes and Mermaid diagram sources are under `docs/`; `project.yml` is the source of truth for the generated Xcode project.

## Build, Test, and Development Commands

- `xcodegen generate` recreates `Claudething.xcodeproj` after changes to `project.yml`. Do not commit the generated project.
- `open Claudething.xcodeproj` opens the app for local development in Xcode.
- `xcodebuild -project Claudething.xcodeproj -scheme claudething -destination 'platform=macOS' build` performs a command-line debug build.
- `xcodebuild -project Claudething.xcodeproj -scheme claudething -destination 'platform=macOS' test` runs all unit tests.
- `make -C docs diagrams` regenerates PNG architecture diagrams from Mermaid sources.
- `./build.sh --no-notarize` creates a local release DMG; plain `./build.sh` requires configured signing and notarization credentials.

## Coding Style & Naming Conventions

Follow existing Swift conventions: four-space indentation, one primary type per file, `UpperCamelCase` types, and `lowerCamelCase` properties and functions. Name protocols by capability (`UsageClient`, `Notifying`) and implementations descriptively (`LiveUsageClient`). Prefer small value types, dependency injection through protocols, structured concurrency, and `@MainActor` for UI state. No formatter or linter is configured, so match nearby code and Xcode formatting. Preserve tolerant decoding for undocumented endpoint and transcript schemas.

## Testing Guidelines

Tests use Swift Testing (`import Testing`, `@Test`, and `#expect`). Add focused regression tests to a matching `*Tests.swift` file. Test function names use descriptive snake case, for example `refresh_without_credentials_enters_transcript_only_without_fetching`. Use deterministic dates and lightweight fakes; avoid live network, Keychain, notification, or filesystem dependencies.

## Commit & Pull Request Guidelines

History follows Conventional Commit-style subjects such as `fix: ...`, `docs: ...`, `build: ...`, and `chore: ...`. Keep commits narrow and imperative. Pull requests should explain the user-visible change, note testing performed, link relevant issues, and include screenshots for popover or settings UI changes. Call out changes involving credentials, signing, transcript access, or network behavior.

## Security & Configuration

Maintain the app's read-only privacy boundary: never write to `~/.claude` or introduce mutating API calls. Do not commit tokens, certificates, notarization profiles, or CI secrets. Keep developer-specific signing configuration out of source changes unless the release process explicitly requires it.
