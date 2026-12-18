# iOS Embedded Runtime Feasibility Audit

Branch: `ios-standalone-port`
Status: source-level architecture finding; no iOS runtime prototype or Xcode build has validated a replacement yet.

## Executive finding

The existing desktop runtime cannot be transplanted into the standalone iOS target as-is. The root executable is a host application, not a portable library: `cmd/cage/main.go` imports the VM/agent runtime, CLI, container environment, desktop client, host integration, host proxy, managed proxy, diagnostics, and workbench. Its startup path configures host runtime behavior and dispatches host CLI operations. The existing Go mobile binding, by contrast, exposes a native signer and a paired `mobilelink` client. It does not expose a local Cage host, VM manager, or Claude Code process runtime.

The standalone target therefore needs a separately designed execution backend. Calling the current limited Swift command interpreter a terminal equivalent would be incorrect.

## Repository evidence

### Desktop entrypoint

The root `cmd/cage/main.go` imports (among other packages):

- `internal/cli` and `internal/workbench` for host CLI execution and workbench orchestration;
- `internal/containerenv`, the root agent-VM package, and host/guest integration;
- `internal/hostproxy` and `internal/managedproxy` for host networking;
- `internal/desktopclient` for the desktop application;
- OS process, signal, filesystem, and syscall packages.

The command help and dispatch include starting/stopping/restarting a guest environment, opening a shell, running commands inside the environment, logging into Claude, and launching the desktop workbench. Those operations are backed by the desktop host and guest runtime.

### Go mobile binding

`mobile/bindings/client.go` exports:

- `Pair` and `Fingerprint`;
- `Open` and `OpenSaved`;
- UI lifecycle methods `StartUI`, `RenewUI`, `Suspend`, `Resume`, and `Close`;
- optional device metadata reporting.

It imports `internal/mobilelink` and `internal/mobilelink/nativeclient`. It does not construct or start the desktop host runtime. Its documented role is the native mobile connection layer.

### Mobile operation boundary

`internal/mobilelink/operations.go` deliberately validates a narrow `/api/mobile/*` route set. It includes CLI session read/list and specific session mutations, browser/desktop surface operations, and device metadata. The mobile transport is not a general pass-through to the full workbench API. Keep this boundary unchanged while developing the standalone app.

### Dependency graph

The root `go.mod` contains host/VM/container/networking dependencies and local replacements into `third_party/`. A successful build of a small Go package for iOS would not establish that the root Cage host can be built or run on iOS. The new standalone target currently links the Swift package under `mobile/standalone`; it does not link the desktop host entrypoint.

## What this means for feature parity

| Desktop capability | iOS standalone direction | Current truth |
|---|---|---|
| Project files and text editing | Native sandboxed workspace and Files picker | Initial local implementation exists |
| Simple file-oriented commands | Explicit workspace command API | Limited interpreter exists; no process execution |
| General terminal / PTY | Requires a separately validated iOS-compatible runtime | Not implemented |
| Claude Code CLI | Requires a supported execution and authentication model | Not implemented |
| Long-running CLI sessions | Requires real process/session lifecycle, persistence and suspension design | Not implemented |
| Linux VM / Docker | Not a drop-in feature on stock iOS | Existing desktop implementation is not portable as-is |
| Remote paired workbench | Keep existing authenticated mobile client as a separate product path | Existing pairing implementation remains untouched |

## Runtime options to evaluate (not yet selected)

1. **Native in-app task engines.** Implement narrowly scoped, explicit operations for supported project tasks. This is the safest immediate path, but it is not a general shell and must never be labelled as one.
2. **Embedded WebAssembly runtime.** Prototype only a sandboxed WASM execution target with explicit filesystem and network capabilities. Evaluate package availability for iOS, memory/CPU limits, interruption handling, artifact import/export, and whether required toolchains can run without spawning host processes. WASM is a distinct execution target, not a Linux VM or automatic compatibility layer for arbitrary desktop CLI tools.
3. **Bundled language runtimes.** Assess each interpreter/toolchain independently for iOS compilation, app size, sandbox behavior, licensing, background execution, and maintenance. Do not promise support for arbitrary downloaded native executables or a persistent daemon.
4. **Official remote AI API integration.** This may provide AI features without a user's PC, but it is not equivalent to Claude Code running locally and may use separate API billing/authentication. Do not silently substitute API credentials for a Claude subscription or claim account compatibility that has not been verified.

No option is selected by this audit. A prototype must prove a real command/task, real file I/O, cancellation, app suspension/resumption, resource bounds, and error handling before the capability registry can be upgraded.

## Mandatory preservation and security gates

- Do not change the existing pairing, relay, host pinning, device signing, saved lookup capability, or mobile operation allowlist as part of runtime experiments.
- Do not migrate, copy, or reinterpret existing Claude credentials without an explicit user-visible authentication design.
- Do not automatically replay prompts, approvals, uploads, deletes, or other mutations after reconnect.
- Do not add IP rotation, account cycling, rate-limit evasion, or CAPTCHA workarounds.
- Do not expose host secrets or saved pairing capabilities to the WebView or JavaScript.
- Do not mark any capability `implemented` based on a UI screen, mock output, isolated test double, or an unverified build.

## Next validation sequence

1. Build a minimal isolated runtime spike in a separate package/target; do not modify the paired-client path.
2. Run one genuine task against an app-sandbox project and verify output and filesystem boundaries.
3. Test cancellation, memory limits, background/foreground transitions, and recovery after forced termination.
4. Add automated tests using the production storage/runtime implementation, not only test doubles.
5. Run the actual Xcode Simulator build and then physical-device tests before changing capability status.
6. Only after these gates, decide whether the selected runtime can support any subset of the desktop CLI/session experience.

## Validation status

- Source files inspected: `cmd/cage/main.go`, `mobile/bindings/client.go`, `internal/mobilelink/operations.go`, and root `go.mod`.
- Source-level conclusion: the existing Go mobile package is a paired client, not the standalone host.
- No WASM/runtime prototype has been built.
- No root Go iOS build, Xcode build, simulator run, device run, or IPA build has been verified by this audit.
