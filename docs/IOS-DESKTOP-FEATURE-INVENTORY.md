# Desktop Feature Inventory for the iOS Standalone Port

Branch: `ios-standalone-port`
Status: source-level inventory, not implementation sign-off.

This inventory is grounded in the current repository source. It deliberately separates **UI parity** from **runtime parity**: reusing a React screen does not make the feature work unless its API and execution backend exist on iOS.

## A. Workbench and navigation

| Feature | Source evidence | iOS work |
|---|---|---|
| Workbench shell, home, sidebar, pane navigation | `ui/src/main.jsx`, `desktop-entry.jsx`, `workspace-sidebar.jsx`, `pane-headers.jsx` | Reuse design tokens and component semantics; replace desktop window assumptions and pointer/keyboard-only interactions |
| Appearance, themes, language | `appearance.jsx`, `appearance.css`, `interface-language.mjs`, `locales/` | Portable UI/state; persist preferences in app container |
| Project order, pins, appearance, tabs | `workspace-state.mjs`, `workspace-layout.js`, `workspace-tabs.jsx` | Reuse pure state logic where browser APIs are not assumed; native persistence adapter |
| Multi-pane terminal layout | `terminal-splits.mjs`, `terminal-split-view.jsx`, tests | Keep layout concepts; on narrow screen use an equivalent pane switcher/stack without deleting panes or state |

## B. Execution and sessions

| Feature | Source evidence | iOS work |
|---|---|---|
| CLI session list, archive, restore, delete, pin/filter | `cli-sessions.jsx`, `cli-session-state.mjs` | UI/state portable; requires a supported local process/session runtime |
| Interactive terminal stream, reconnect/replay, resize | `terminal-stream.mjs`, terminal components | A first native local console now executes a deliberately limited set of sandboxed workspace commands (`pwd`, `ls`, `cd`, `cat`, `head`, `tail`, `wc`, `grep`, `find`, `tree`, `du`, `mkdir`, `touch`, `echo`, `help`). The `tree` view is limited to depth 8 and 1,000 entries. Filename search is recursive and bounded to 5,000 entries / 100 matches. It does not provide a POSIX shell, PTY, process spawning, shell scripts, or Claude Code execution. Full terminal parity remains unimplemented |
| Claude Code invocation and account scheduling | `cmd/cage/main.go`, `internal/cli`, `ui/src/claude-accounts.jsx` | Provider auth and CLI execution need explicit design; do not assume macOS/Linux CLI binaries run on iOS |
| Workbench account state and usage | `claude-accounts.jsx`, `account.jsx`, `session-account.jsx` | UI portable; secure credential storage and provider API constraints must be reviewed |
| Session persistence and recovery | `cli-session-state.mjs`, `paused-session.jsx`, `project-recovery.jsx` | Portable state logic; durable local storage and iOS process suspension handling required |

## C. Projects, files, browser

| Feature | Source evidence | iOS work |
|---|---|---|
| Workspace/project selection and recovery | `workspace-sidebar.jsx`, `project-dialog.jsx`, `project-recovery.jsx` | Native app-sandbox project catalog supports create, rename, recency ordering, and scoped workspace access; project rename is exposed in the iOS project-list context menu. Files document picker imports files into the sandbox; individual files and complete project folders can be exported through the native iOS document exporter. ZIP archive packaging, project-folder import, transfer progress/background transfer, and full desktop transfer parity remain unimplemented |
| Upload/download/file transfer | `file-transfer.js`, `browser-uploads.jsx`, `browser-downloads.jsx` | Native document picker, share sheet, progress, background transfer where supported |
| Browser tabs/address bar/history/favorites/cookies | `browser-address-bar.jsx`, `browser-settings.jsx`, `browser-history.jsx`, `browser-favorites.jsx`, `browser-cookies.jsx` | WKWebView adapter; extension, cookie, popup, download, and authentication parity require separate tests |
| Browser extensions | `browser-extensions.jsx` | Do not assume desktop extension APIs exist in WKWebView; document compatible subset |
| Clipboard and image transfer | `shared-clipboard.mjs`, `image-transfer.js`, `terminal-clipboard.mjs` | UIPasteboard / Photos picker adapter with explicit privacy permission and paste semantics |

## D. Desktop, guest environment, infrastructure

| Feature | Source evidence | iOS work |
|---|---|---|
| Claude Desktop window and job management | `claude-desktop.jsx`, `claude-desktop-job.mjs`, `desktop/NativeInput.swift` | The macOS Claude Desktop application cannot be hosted as a native iOS process. Preserve the workflow concept only through a clearly defined supported alternative; no fake desktop window |
| Guest OS selection and VM lifecycle | `guest-system-picker.jsx`, `internal/guestos`, `internal/vm`, `internal/limaembed` | Existing host VM architecture is not a drop-in iOS runtime; isolate these features behind explicit capability states |
| Containers and Docker-like workflows | `internal/containerenv`, `cmd/cage/main.go` | No general Docker daemon / privileged host runtime on stock iOS; evaluate WASM or constrained interpreters only as distinct execution targets |
| Proxy, Tailscale, network routing | `proxy-settings.jsx`, `tailscale.jsx`, `internal/hostproxy`, `internal/managedproxy` | Network Extension entitlements and Apple's supported APIs required; cannot port host network configuration as-is |
| Remote host and relay | `remote-hosts.jsx`, `internal/remotehost`, `internal/remotelink`, `internal/relay` | This is the existing remote-client capability, not a substitute for standalone local execution |

## E. Safety, plugins, diagnostics, device services

| Feature | Source evidence | iOS work |
|---|---|---|
| Tool approval and safety checks | `host-approval-modal.jsx`, `host-approval-state.mjs`, `safety.jsx` | Preserve approval details and explicit consent; local execution policy must be implemented independently |
| Plugins and plugin pages | `host-plugins.jsx`, `plugin-view.jsx`, `plugin-view-host.mjs` | Audit each plugin transport, permissions, and native dependency; do not imply all host plugins are portable |
| Diagnostics and error reporting | `diagnostics.jsx`, `diagnostics.mjs`, `backend-message.mjs` | Portable with privacy review and local log export |
| Audio input/output | `audio.jsx`, `audio-input.js`, `audio-output.js` | AVAudioSession/AVAudioEngine adapter, microphone permission, interruptions, route changes |
| Notifications and app updates | `notifications.mjs`, `app-updates.jsx`, `internal/appupdate` | Local notifications and App Store/TestFlight-compatible update lifecycle; no desktop updater on iOS |
| Password vault and account privacy | `password-vault.jsx`, `account-privacy.jsx` | Keychain-backed storage and explicit biometric policy; never reuse browser localStorage for secrets |

## F. Backend dependency finding

The desktop Go entrypoint `cmd/cage/main.go` imports the agent VM, CLI, container environment, desktop client, host, host proxy, managed proxy, diagnostics, and workbench packages. This confirms that the desktop app is not merely a web UI: its feature set is coupled to a host process and guest environment.

The current iOS build script `mobile/build.sh` builds the existing Go mobile bindings and Xcode app, while `mobile/build-ui.mjs` bundles the separate phone entry `ui/mobile.html`. The current mobile README describes QR/pairing with a computer. Therefore the existing iOS target cannot be relabeled as standalone without replacing its runtime contract.

## G. iOS capability policy

Use four explicit states in code and UI:

- `implemented`: runs locally on iOS and has automated/device tests.
- `adapter_required`: same user-visible feature, implemented through a native iOS API.
- `platform_limited`: a documented subset is possible; unsupported actions must be visible.
- `blocked_on_stock_ios`: the desktop mechanism cannot run on an ordinary non-jailbroken iPhone.

Never use `implemented` for a screen-only mock, a remote PC feature, or an unverified build.

## H. Build order

1. Preserve and reuse the existing visual system and pure state modules.
2. Build the new app shell and secure workspace/file model.
3. Implement browser, credentials, networking, audio, and notifications adapters.
4. Expand local execution only after selecting a technically and legally viable runtime; the current console is intentionally restricted to workspace file operations and must not be presented as a general shell.
5. Migrate session, terminal, approval, and plugin workflows against real local APIs.
6. Build on Xcode CI, run unit tests, then validate on a physical iPhone.

## I. Network and account-safety gate

The native pairing and saved-connection call chain is mapped in [`IOS-NATIVE-CONNECTION-FLOW.md`](IOS-NATIVE-CONNECTION-FLOW.md). Existing Go regression coverage and physical-iPhone test gaps are listed in [`IOS-CONNECTION-TEST-COVERAGE.md`](IOS-CONNECTION-TEST-COVERAGE.md).

The standalone port has a separate mandatory transport contract in [`IOS-NETWORK-TUNNEL-AND-ACCOUNT-SAFETY.md`](IOS-NETWORK-TUNNEL-AND-ACCOUNT-SAFETY.md). It documents the existing relay, pairing, peer identity, TLS pinning, saved-room lookup, recovery, authorization, revocation, and credential-redaction invariants. Network/tunnel features cannot be marked implemented until their end-to-end compatibility tests pass. The iOS app must not change Claude session egress, rotate IPs, replay prompts or approvals, or weaken host-side account/project authorization.

## I. Source references

- `mobile/README.md` — documents current pairing-based phone product and build flow.
- `mobile/ios/CageMobile/CageMobile.swift` — current SwiftUI connection model, Keychain-backed host trust, relay pairing, and WKWebView workspace.
- `mobile/build.sh` and `mobile/build-ui.mjs` — existing mobile build graph.
- `ui/src/api.js` — workbench API client; routes requests to `/api/*` on a running Cage backend.
- `ui/src/cli-sessions.jsx` — CLI session UI calls `/api/cli/*`.
- `ui/src/terminal-stream.mjs` — terminal output stream protocol and reconnect/replay behavior.
- `ui/src/guest-system-picker.jsx` — guest OS state via `/api/environment/guest-systems`.
- `cmd/cage/main.go` — desktop Go runtime entrypoint and subsystem dependencies.
- `internal/mobilelink/pair.go`, `internal/mobilelink/nativeclient/client.go`, `internal/workbench/mobile_pair.go`, `internal/relay/server.go`, `internal/workbench/websocket.go` — pairing, native signer, enrolled phone lifecycle, opaque relay, and WebSocket origin checks.
- `cmd/cage-mobile-link/README.md` — native-client API, saved connection lifecycle, device revocation, and end-to-end test command.
- `docs/IOS-NETWORK-TUNNEL-AND-ACCOUNT-SAFETY.md` — mandatory network, tunnel, identity, retry, and Claude-account safety contract.


## J. Embedded runtime feasibility

A source-level feasibility audit is recorded in [`IOS-EMBEDDED-RUNTIME-FEASIBILITY.md`](IOS-EMBEDDED-RUNTIME-FEASIBILITY.md). It confirms that `cmd/cage/main.go` is a host/VM application entrypoint while `mobile/bindings/client.go` exposes the paired mobile client only. The existing Go mobile binding is not a standalone host runtime. General terminal/PTY, Claude Code CLI, and persistent CLI sessions remain unimplemented pending a separately validated iOS execution backend. The existing mobile route allowlist and pairing/authentication chain are preservation boundaries, not runtime shortcuts.
