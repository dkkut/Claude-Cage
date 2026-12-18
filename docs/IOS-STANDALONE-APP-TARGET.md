# Cage Standalone iOS application target

This is a new, isolated Xcode application target. It does not replace or edit the existing
`CageMobile` or `CageMobileBasic` application targets.

## Xcode setup

- Project: `mobile/ios/CageMobile.xcodeproj`
- Scheme: `CageStandalone`
- Target: `CageStandalone`
- Bundle identifier: `io.github.dkkut.claude-cage.standalone`
- Minimum iOS: 17.0
- Entry point: `mobile/standalone/ios/CageStandaloneApp.swift`
- Local Swift package: `mobile/standalone`
- Core product: `CageStandaloneCore`

The target launches a native tab shell with three areas: a local project/file workspace, a capability center that explicitly reports unfinished or iOS-limited features, and appearance settings (system/light/dark). The workspace supports project creation, folder and empty text-file creation, directory navigation, text-file editing with conflict-aware save, and single-file import from Files (up to 16 MiB). File creation rejects path separators and existing names (case-insensitively). The selected project also exposes a native local console with `pwd`, `ls`, `cd`, `cat`, `mkdir`, `touch`, `echo`, and `help`; it is confined to that project's sandbox. It is not a POSIX shell, does not spawn processes, and cannot execute Claude Code. Its workspace is placed inside the app's Application Support directory and is private to the app sandbox.

## Build locally on macOS

From the repository root:

```sh
xcodebuild -project mobile/ios/CageMobile.xcodeproj \
  -scheme CageStandalone \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

Core package checks:

```sh
swift build --package-path mobile/standalone
swift test --package-path mobile/standalone
```

GitHub Actions runs these checks and builds the standalone simulator target in
`.github/workflows/ios-standalone-core.yml`.

## Current scope and explicit non-claims

This is an application target and a first local workspace surface, not a complete port of
the desktop product. It does not yet include Claude execution, a local shell/runtime,
terminal sessions, browser automation, Docker/VM hosting, desktop plugins, or the existing
paired-host tunnel. Those capabilities must be implemented or honestly marked unavailable
before they appear as working controls.

The existing pairing/tunnel implementation and its keys are deliberately not imported,
modified, or replaced by this first standalone target. No credentials are migrated.
