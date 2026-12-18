# iOS Standalone Port — Source Audit

Branch: `ios-standalone-port`

Audit basis: repository source on this branch, including `mobile/README.md`, `mobile/ios/CageMobile/CageMobile.swift`, `mobile/build.sh`, `mobile/build-ui.mjs`, `ui/src/main.jsx`, `ui/src/desktop-entry.jsx`, and the root Go module.

## 1. Verified current architecture

- The existing iOS app is a **paired remote client**, not an autonomous host/runtime. The mobile README explicitly describes connecting to a computer using QR code or pairing code, then viewing projects, continuing Claude Code sessions, approving tools, and operating the host browser / Claude Desktop.
- The current iOS app is a SwiftUI application that stores trusted host access in Keychain, pairs through a relay, maintains connected devices, and hosts web content in `WKWebView`.
- The mobile UI is built separately through `mobile/build-ui.mjs`; the iOS build script invokes the Go mobile bindings build and Xcode.
- The desktop workbench UI is a large React application rooted at `ui/src/desktop-entry.jsx` and `ui/src/main.jsx`. It includes workspace/project navigation, multiple terminal panes, browser, Claude Desktop integration, accounts, plugins, settings, audio, file transfer, remote display, safety/approval flows, and more.
- The root Go module contains substantial platform/runtime dependencies, including VM/container/networking and host integration packages. Those dependencies must be audited individually before attempting reuse on iOS.

## 2. Non-negotiable preservation rules

1. Keep the existing desktop implementation unchanged.
2. Keep the existing `mobile/ios/CageMobile` paired-client target unchanged.
3. Build the standalone implementation in a separate directory and target; do not silently repurpose the current remote client.
4. Preserve desktop information architecture, labels, workflows, visual tokens, and feature semantics. Only adapt layout and interaction for the iPhone form factor.
5. Every desktop feature must be traced to source files and assigned an explicit iOS status. Never present a placeholder as implemented functionality.
6. Do not change Go module versions, replacements, or shared runtime behavior without a source-level compatibility analysis and tests.

## 3. Initial capability classification

| Capability area | Desktop evidence | Initial iOS assessment |
|---|---|---|
| Workbench shell and navigation | `ui/src/main.jsx`, `ui/src/desktop-entry.jsx` | Portable UI; adapt responsive layout and native lifecycle |
| Projects/workspaces | workspace and project modules in `ui/src` | Local project storage and document-picker integration required |
| Terminal / CLI sessions | terminal components and Go backend | Requires an iOS-compatible execution backend; no general host shell entitlement |
| Claude Code sessions | CLI session UI and backend | Provider/network authentication and execution model require audit |
| Claude Desktop | `ui/src/claude-desktop.jsx` and desktop integration | Desktop app itself cannot be embedded/launched on iOS; feature needs an explicit supported equivalent or be marked blocked |
| Browser | browser components and host browser APIs | WKWebView can provide a local browser, but extension/download/cookie parity needs per-feature review |
| VM / Linux guest / Docker | root Go module and guest/runtime modules | Do not assume macOS virtualization APIs or Docker are available on iPhone; major platform constraint |
| File operations | file transfer and browser upload/download modules | Files app/document picker and app sandbox adapters required |
| Tool approvals / safety | approval overlay and safety modules | UI is portable; execution authorization must be implemented locally and tested |
| Plugins | plugin host/view modules | Each plugin API and native dependency needs compatibility review |
| Audio / microphone | audio input/output modules | AVFoundation adapter required; background execution is limited |
| Accounts / credentials | account and privacy modules; Keychain in current iOS app | Keychain-backed standalone credential store required |
| Updates | desktop update modules and mobile build docs | iOS distribution/update flow must follow Apple signing and installation rules |

This table is a first-pass classification, not a claim that the listed features have already been ported.

## 4. iOS platform constraints to design around

- Apps run inside the iOS sandbox. There is no general root access or unrestricted access to the host filesystem.
- iOS does not provide a general-purpose Docker daemon or an unrestricted Linux/KVM host environment to third-party apps.
- Arbitrary downloaded executable code and self-updating native binaries are not a viable substitute for an App Store-compliant app architecture.
- Background execution is scheduled and constrained; a persistent desktop-style daemon cannot be assumed.
- Network-dependent AI providers remain network-dependent. “Standalone” means the app does not require the user's PC or VPS for its local app workflows; it does not make remote AI services work offline.
- Local inference, if desired, must be separately evaluated for model size, memory, thermal load, device compatibility, and licensing.

These constraints must be visible in the product and capability matrix; they must not be hidden behind fake terminal output or simulated VM controls.

## 5. Next engineering stages

### Stage A — complete source inventory
- Enumerate every desktop UI module and every native/backend API used by the workbench.
- Trace each UI action to its backend implementation.
- Identify platform-specific code paths and the existing iOS pairing bridge.
- Produce a complete feature-parity matrix with source references and test requirements.

### Stage B — standalone app foundation
- Add a new SwiftUI app target under `mobile/standalone` without modifying existing targets.
- Add a capability registry that distinguishes implemented, adapter-required, unsupported-by-iOS, and not-yet-audited states.
- Add secure local persistence, workspace/document-picker access, lifecycle handling, and diagnostics.
- Reuse the original UI assets and design tokens where technically appropriate.

### Stage C — portable feature migration
- Port shared state machines and pure logic where platform-independent.
- Implement native iOS adapters for files, credentials, networking, browser, audio, notifications, and input.
- Keep desktop-only VM/host functions clearly separated from portable UI.

### Stage D — runtime decision and validation
- Decide which execution features can run locally on iOS, which require an explicitly configured external provider, and which are blocked by iOS.
- Add unit tests for shared logic and iOS adapter tests.
- Build and sign on macOS/Xcode CI. A successful repository write is not evidence of a successful iOS build.

## 6. Current status

- [x] Dedicated branch created from `main`.
- [x] Repository write permission verified.
- [x] Initial source audit recorded.
- [ ] Complete desktop/backend feature inventory.
- [ ] Standalone Xcode target and app shell.
- [ ] Native iOS adapters.
- [ ] Feature parity implementation and tests.
- [ ] Signed IPA build and device validation.

## 7. Additive standalone-core progress (source-level only)

The separate Swift package under `mobile/standalone` now contains:
- `WorkspaceStore`: app-container-only file operations, traversal and symlink rejection, and bounded reads/writes.
- `WorkspaceProjectCatalog`: UUID-backed project directories, persistent metadata, rename and last-opened tracking. It intentionally does not delete projects.
- `WorkspaceDocumentEditor`: UTF-8 text buffers with optimistic concurrency checks. Saving uses a store-level locked compare-and-write operation against the exact original bytes; an observed external modification produces a conflict instead of a silent overwrite. Binary files are rejected rather than lossy-decoded.
- `WorkspaceBrowserView`: an initial SwiftUI project/file browser with project creation, directory navigation, a text editor, conflict-aware save, Files document import into the app sandbox, per-file export, and whole-project folder export through SwiftUI's native document exporter. Imports are limited to 16 MiB and receive a non-overwriting name when a collision exists. Project snapshots are built through the sandboxed store with limits of 5,000 entries, 32 directory levels, and 64 MiB total file data; individual reads retain the store's 16 MiB ceiling. ZIP packaging and project-folder import are not implemented.
- `CageDesignTokens`: native palette and geometry values mapped from the desktop `ui/src/style.css` defaults and the Codex dark preset in `ui/src/appearance-presets.mjs`. The first SwiftUI browser uses these shared colors; it is not yet a full recreation of the desktop workbench.
- XCTest source coverage for path safety, project persistence, editor saves, and external-change conflicts.

The SwiftUI browser is a functional first shell, not yet a visual match for the desktop workbench. A macOS SwiftPM build/test workflow has been added at `.github/workflows/ios-standalone-core.yml`; a successful workflow run has not yet been observed. These sources are not yet integrated into an Xcode application target or the desktop React UI. No SwiftPM/Xcode test run, IPA build, or physical-device validation has been performed. The existing paired iOS app and its Go/Relay/P-256 connection path remain unchanged.

## Standalone application target

- A separate `CageStandalone` iOS application target and shared Xcode scheme now exist in the existing Xcode project. It links the local `mobile/standalone` Swift package and launches the local workspace browser. The original `CageMobile` and `CageMobileBasic` target definitions remain present and are not repurposed.
- The target uses bundle ID `io.github.dkkut.claude-cage.standalone`, iOS 17 minimum, and an app-private Application Support workspace.
- Build instructions and scope limits: `docs/IOS-STANDALONE-APP-TARGET.md`.
- GitHub Actions now also builds the new target for the iOS Simulator SDK. No successful run has been verified yet; do not treat the target as build-validated or IPA-ready.

## Native shell progress

- `CageWorkbenchShell`: a native iPhone tab shell for the local workspace, capability-status center, and system/light/dark appearance preference. The capability center deliberately exposes incomplete/blocked items as status information rather than fake launchable tools.
- The workspace browser now supports creating subfolders and empty text files in addition to projects, navigation, text editing, conflict-aware saves, and Files import. File creation rejects path separators and case-insensitive name collisions. Folder creation is covered by `WorkspaceStoreTests`.

- `LocalCommandRunner` and `LocalCommandConsoleView`: first real native command surface, scoped to the selected project workspace. Supported commands are `pwd`, `ls`, `cd`, `cat`, `mkdir`, `touch`, `echo`, and `help`; parser rejects shell operators and does not launch processes. Capability remains `platform_limited`, not full terminal parity.
- `WorkspaceStore.createFileIfAbsent` serializes case-insensitive existence checks and empty-file creation under the workspace lock; this backs the console's `touch` operation and the file-browser create action. Regression coverage also verifies dangling symlinks are rejected by this path.


## Embedded runtime feasibility follow-up

- [x] Inspected the desktop `cmd/cage/main.go` entrypoint and confirmed its host/VM/process-oriented dependency graph.
- [x] Inspected `mobile/bindings/client.go` and confirmed it exports pairing, saved remote connection, UI lifecycle, and device metadata—not a local Cage host runtime.
- [x] Inspected `internal/mobilelink/operations.go` and recorded its narrow mobile API allowlist as a preservation boundary.
- [x] Added `docs/IOS-EMBEDDED-RUNTIME-FEASIBILITY.md` with evidence, execution options, and validation gates.
- [ ] Select and prototype a genuine iOS-compatible local execution runtime.
- [ ] Validate that runtime using production storage, cancellation, app lifecycle, resource bounds, and Xcode/device tests.

No desktop runtime or existing mobile pairing code was changed by this audit. No WASM prototype, root Go iOS build, Xcode build, simulator/device run, or IPA build has been verified.


## Standalone credential storage foundation

- Added `StandaloneCredentialVault`, a separate Keychain generic-password namespace for the standalone target.
- Stored values are opaque `Data`; items use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, so they are not iCloud-synchronized and are unavailable while the device is locked.
- Supports set/replace, read, and idempotent remove. Identifiers are validated and service namespaces are isolated.
- Added XCTest source coverage for missing values, binary data round-trip, replacement, idempotent removal, invalid identifiers, and service isolation.
- This vault does not read or migrate the existing paired-client device key, relay lookup capability, host trust record, browser cookies, or Claude credentials. No authentication UI or provider login has been wired to it yet.
- Tests have been added to the package but have not been executed in Xcode/SwiftPM in this environment. No IPA/device validation is claimed.


## Project catalog integrity hardening

- Catalog loading now validates every persisted record before exposing projects: unique UUIDs, case-insensitive unique names, valid bounded names, canonical UUID-derived storage paths, and an existing real workspace directory.
- Added regression test sources for path tampering, duplicate identities, and duplicate case-insensitive names in persisted JSON.
- These checks reject malformed catalog state rather than silently repairing or redirecting it. Existing project directories and files are not deleted or rewritten during validation.
- Test source has been committed but has not been run on an Apple toolchain; no CI success or IPA build is claimed.


## Workspace-wide search

- Added bounded recursive search for project files by filename and UTF-8 text content, with case- and diacritic-insensitive matching.
- Search limits are explicit: at most 5,000 directory entries, 100 matches, and 1 MiB per file. Larger files are skipped and reported; binary/non-UTF-8 files are ignored.
- Search uses the existing sandboxed WorkspaceStore, so path validation and symbolic-link rejection remain in force. It does not execute or index file contents persistently.
- The project browser exposes project-name filtering and project-wide file/content search. Selecting a content result opens the existing conflict-aware editor.
- Added XCTest source coverage for nested content matches, filename matches, empty queries, oversized-file skips, and bounded result/entry counts.
- This is local workspace search only; it is not a replacement for the desktop global search/indexing subsystem. Tests and UI compilation have not yet been verified on Xcode/Apple SDK.

- Search rechecks actual file byte counts after reading, so a file that grows between directory enumeration and reading cannot bypass the configured 1 MiB search ceiling.
- Catalog initialization now distinguishes a missing catalog file (a new/empty workspace) from an existing catalog that references a missing project directory. Corrupt records propagate an error instead of being silently presented as an empty project list; a regression test covers this case.
