# iOS native connection: source-of-truth flow map

Status: source audit. No protocol implementation was changed by this document.

## Why this map exists

The iOS application already calls the repository's native Go mobile binding. The port must preserve that integration rather than reimplementing relay, TLS, peer authentication, or HTTP/2 in Swift.

This document clarifies a subtle but important distinction: first-time pairing uses a temporary Ed25519 bootstrap identity, while the enrolled iPhone's stable device identity is a Secure Enclave P-256 key. They serve different protocol stages and must never be treated as interchangeable.

## Actual call chain in the current source

### First-time pairing

1. Swift `ConnectionModel.pair(code:)` calls Objective-C `CMConnection.pair(code:relay:)`.
2. `NativeConnection.m` obtains the platform device key through `CMDeviceKey`, then calls generated binding `CagemobilePair`.
3. Go `mobile/bindings/client.go:Pair` computes the device fingerprint and calls `mobilelink.RedeemPair`.
4. `internal/mobilelink/pair.go:RedeemPair` parses the one-time `CAGE1:` pairing code, checks selected relay equality, validates expiry and capability encodings, and creates a temporary Ed25519 identity from the seed embedded in the pairing code.
5. The phone joins the invitation's client room and authenticates the temporary identity against the pinned host identity over the authenticated peer connection.
6. The phone sends its stable Secure Enclave P-256 fingerprint over that temporary authenticated channel.
7. Host-side `AcceptPair` validates the phone fingerprint, invokes the host's save callback, and returns a versioned `PairedHost` record containing relay, host pin, and long-lived lookup capability.
8. Swift parses the returned JSON with `ConnectionFile.parse`, validates the record, and persists the record in Keychain through `HostKeychain.write`.
9. The temporary bootstrap connection is closed. It is not the regular saved-device identity.

### Subsequent saved connection

1. Swift reads the matching `HostAccess` record from Keychain.
2. `CMConnection.connectSaved` calls generated `CagemobileOpenSaved` with relay, lookup capability, and pinned host fingerprint.
3. Go `nativeclient.OpenSaved` obtains the same platform signer and constructs the remote identity from that P-256 signer.
4. The client looks up a fresh one-use room using the saved lookup capability.
5. It joins that room and authenticates the stable P-256 device identity against the independently pinned host identity.
6. Only after peer authentication does the client establish the HTTP/2 mobile protocol and expose the restricted mobile operation allowlist.
7. The local Go loopback server serves the bundled mobile UI to a private WKWebView. The one-use launch URL is restricted to the exact 127.0.0.1 origin and must not be logged or exposed to page JavaScript.

## Key ownership and persistence

- Stable device private key: iOS Keychain/Secure Enclave, non-exportable, P-256, permanent tag `io.github.lee-xeo.claude-cage.mobile.device.v1`.
- Stable device public identity: SubjectPublicKeyInfo DER; fingerprint is SHA-256 over that DER encoding, represented as `sha256:` plus standard Base64.
- Stable host identity: independently checked host pin, stored with the saved host record.
- Saved pairing lookup capability: Keychain only, non-synchronizable, `WhenUnlockedThisDeviceOnly`.
- Temporary Ed25519 seed: carried only in the short-lived pairing bootstrap payload and used only to authenticate that bootstrap exchange. It must not replace the P-256 device key.
- Relay room/client tokens: short-lived transport credentials; never use as permanent identity.
- WebView: receives neither device private key nor saved lookup capability.

The current native iOS code uses a distinct simulator-only software identity only for simulator Debug builds. Release/device builds must not enable that identity path.

## Lifecycle semantics

- `Suspend`: persistent native client cancels in-flight recovery and closes its relay tunnel so a backgrounded app does not hold a stale room slot.
- `Resume`: restores the loopback UI listener if iOS reclaimed it and starts at most one coalesced saved-room recovery if the transport is disconnected.
- `OpenSaved`: resolves a fresh room. If the room disappears during the initial join, it permits one fresh directory lookup/replacement-room attempt within the same bounded deadline. It does not retry failed peer authentication.
- `Do(GET)`: a transport read may reconnect and retry the read.
- `Do(POST)`: never automatically replay a mutation after transport failure. This includes prompts, approvals, stop, delete, upload, and other state-changing mobile operations.
- `Close`: closes local UI server/browser and the peer connection.
- Host-side revoke: remains authoritative; mobile must not keep an alternate bypass credential.

## Protocol boundaries that must remain unchanged

- Relay is a rendezvous/opaque-frame forwarding layer, not an authority that authenticates a Cage host.
- The peer TLS authentication and host pin are independent of relay room bearer tokens.
- The mobile API is an explicit allowlist in `internal/mobilelink/operations.go`; do not broaden it to the full desktop workbench API.
- Browser cookies and redirects do not cross the mobile peer link. The local browser session is separately established by a short-lived entry ticket.
- Host-side project, account, approval, endpoint, and device authorization remain authoritative.
- Relay origin validation, room capability validation, TLS verification, HTTP/2 initialization, and request-size limits remain in the Go implementation.

## Required tests and verification

Run the repository's existing tests before and after any change touching these paths:

```sh
go test ./internal/mobilelink/... ./internal/remotelink/... ./internal/relay/...
go test ./mobile/bindings/...
```

The exact commands should be checked against the repository's current Go module/workspace setup before execution. Also run the native client's documented integration test command from `cmd/cage-mobile-link/README.md` in a controlled environment with an actual host and relay.

Device-level iOS checks must verify:
- device key survives app relaunch and OS upgrade;
- device key is not silently regenerated when Keychain access fails;
- pairing rejects expired codes, wrong relay, wrong host pin, malformed capabilities, and untrusted device fingerprints;
- saved connection uses the same P-256 key and the pinned host identity;
- background/foreground transitions do not create duplicate rooms or concurrent reconnect storms;
- a failed POST is never replayed;
- revoked device cannot reconnect;
- wrong host identity and invalid TLS are hard failures;
- loopback launch URL and credentials never enter logs or JavaScript.

## No-migration rule

Do not delete, rotate, rename, regenerate, or migrate the existing device key, host pin, Keychain records, relay settings, or pairing lookup token as part of UI porting. Any required credential migration needs a separately designed, backwards-compatible migration with tests and an explicit user-visible recovery path.
