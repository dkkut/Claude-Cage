# Existing connection regression tests: coverage and gaps

This is a source inventory, not a test-run report. No claim is made here that the tests were executed in this environment.

## Existing automated coverage located on the default branch

| Test source | Coverage visible in source |
|---|---|
| `internal/mobilelink/pair_test.go` | One-time pairing, selected-relay mismatch, modified bootstrap seed rejection, successful device enrollment, expired pairing, malformed manual pair codes |
| `internal/mobilelink/nativeclient/client_test.go` | Rebinding a reclaimed loopback listener, one-use WebView entry renewal, suspend cancellation, recovery generation behavior, foreground not waiting on stale recovery |
| `internal/mobilelink/link_test.go` | Native client through a real in-process relay, mobile API calls, host lock response propagation, request allowlist, redirect refusal, local WebView bootstrap, host-side filter enforcement |
| `internal/mobilelink/operations_test.go` | HTTP method/path/query allowlist, strict session and surface route shapes, archive operations |
| `internal/relay/server_test.go` | Room authorization, one-use room slots, binary frame forwarding, expiry/shutdown, disconnect cleanup, invalid stream closure, idle timeout, saved-device room lookup and token hashing |
| `internal/remotelink/*_test.go` | Peer identity and TLS handshake tests (inspect package test list before changing these paths) |

## Important coverage gap: native Apple key store

The Go tests use test signers and can prove the Go protocol contract, but they do not prove that the iOS Secure Enclave implementation is correct on physical devices. The Objective-C implementation must be tested with actual iOS builds and devices.

Required device-only checks:
- key generation and retrieval with Secure Enclave on supported iPhone hardware;
- same public fingerprint before and after app restart;
- Keychain locked/unavailable behavior does not silently generate a new identity;
- key remains device-only and non-exportable;
- pairing succeeds using temporary Ed25519 bootstrap plus stable P-256 device fingerprint;
- saved connection succeeds using the same P-256 signer;
- app background/foreground transitions preserve one active logical device session;
- iOS listener reclamation and local UI renewal work after suspension.

## Required test execution record before release

For every candidate commit, record:
- exact Git commit SHA;
- Go version and Xcode version;
- exact test commands and exit codes;
- race-detector result;
- whether a real relay or an in-process test relay was used;
- whether a physical iPhone or simulator was used;
- whether the host was restarted, the relay restarted, and device trust revoked;
- unresolved failures.

Suggested baseline commands, after checking repository module/workspace configuration:

```sh
go test ./internal/mobilelink/... ./internal/remotelink/... ./internal/relay/...
go test -race ./internal/mobilelink/... ./internal/remotelink/... ./internal/relay/...
go test ./mobile/bindings/...
```

The documented native end-to-end harness in `cmd/cage-mobile-link/README.md` should also be run against the exact candidate backend binary. A passing package test suite is necessary but does not replace iOS device tests.

## Release gate

Do not mark tunnel, pairing, saved host, reconnect, or account authorization as complete until both Go regression tests and the required physical-device checks pass. Do not weaken existing assertions to get a green build. Preserve all test fixtures and existing regression tests when adding new iOS coverage.
