# iOS network, tunnel, identity, and Claude-account safety contract

Status: source-derived compatibility contract for the standalone iOS port. This document does not claim that the iOS implementation is complete.

## Non-negotiable rule

The mobile port must preserve the existing Cage connection protocol and its security boundaries. It must not invent a replacement tunnel, silently downgrade peer authentication, change relay selection, replay application requests after reconnect, or change the network egress used by Claude sessions.

A missing or incompatible transport feature is a release blocker. It must be reported as unavailable until implemented and tested; it must never be represented as connected or working.

This contract is about preserving Cage behavior and avoiding accidental account-risk behavior. It cannot guarantee that Anthropic will never restrict an account. Claude access and account enforcement are controlled by Anthropic.

## Source paths inspected

The following source files were inspected on the repository default branch while preparing this contract:

- `internal/mobilelink/pair.go`
- `internal/workbench/mobile_pair.go`
- `internal/mobilelink/nativeclient/client.go`
- `internal/relay/server.go`
- `internal/workbench/websocket.go`
- `cmd/cage-mobile-link/main.go`
- `cmd/cage-mobile-link/state.go`
- `cmd/cage-mobile-link/README.md`
- `mobile/ios/CageMobile/ConnectionFile.swift`

The desktop source remains authoritative. The iOS branch must be checked against the exact source revision used for each build; protocol compatibility cannot be inferred from matching UI labels.

## Connection architecture that must remain intact

1. **Relay is a byte-forwarding rendezvous service.** `internal/relay` pairs two outbound WebSocket peers and forwards opaque frames. It does not replace host/client authentication or application authorization.
2. **The peer authenticates inside the relay tunnel.** The relay room token is a short-lived transport capability, not a device identity. The TLS peer identity and pinned host identity must still be verified end-to-end.
3. **Pairing and normal sessions are distinct.** A short-lived pairing/bootstrap room establishes trust. A regular workbench room is then established using the enrolled device identity. Never reuse a bootstrap credential as a permanent device identity.
4. **Saved connections use a lookup capability only to discover a fresh room.** The app must then perform the existing peer-authenticated connection. A saved lookup token is sensitive and belongs in Keychain, not WebView storage, logs, URLs, analytics, or clipboard history.
5. **Application requests remain separate from transport recovery.** Reconnect restores the transport/session view; it must not automatically repeat a Claude prompt, tool approval, file write, stop command, or other state-changing request.
6. **Host-side authorization remains authoritative.** Project access, account lock state, approval checks, CLI session permissions, and mobile endpoint allowlists stay on the host. A phone session must not gain desktop-admin access through a cookie or a broad proxy.
7. **Revocation must close active access.** Removing the enrolled device's trust record must invalidate its active room/bridge, not merely hide the device from the UI.

## Cryptographic and credential invariants

### Existing UI-managed pairing path

- Pair-code prefix: `CAGE1:`; manual form: `CAGE-`.
- Pair payload includes relay origin, room ID, short-lived room token, temporary Ed25519 seed, pinned host fingerprint, and expiry.
- Temporary seed and pinned server identity are transferred over the optical/manual bootstrap channel; they are not sent to the relay as device identity.
- Host checks the phone's public-key fingerprint, persists the enrolled device record, and returns a versioned `PairedHost` record.
- Host stores enrolled phone state in a private file; current source supports up to eight enrolled phones.
- Room proof is scoped to the active room and mobile endpoint allowlist. It must not become a general desktop session credential.

### Native-client binding path

- `internal/mobilelink/nativeclient` expects a platform-provided P-256 signer backed by a non-exportable device key.
- Public key encoding is X.509 SubjectPublicKeyInfo; fingerprint is SHA-256 over that DER encoding.
- Signatures are SHA-256 digests with ASN.1 DER (X9.62) ECDSA signatures, not raw `r||s`.
- `OpenSaved` resolves a fresh room using the saved lookup token, then performs the normal authenticated peer connection.
- Device signer and relay credentials stay outside the WebView.

### Do not conflate the two key roles

The current iOS app uses both mechanisms as consecutive stages of one pairing lifecycle; they are not competing mobile-link implementations. The first-time bootstrap tunnel uses a temporary Ed25519 identity embedded in the one-time pairing code. Over that authenticated bootstrap channel, the phone presents the fingerprint of its stable Secure Enclave P-256 device key. The host enrolls that P-256 identity and returns the saved-host lookup record. Subsequent saved connections use the stable P-256 signer via `nativeclient.OpenSaved` and do not reuse the temporary Ed25519 seed.

The exact Swift → Objective-C → gomobile → Go call chain is documented in [`IOS-NATIVE-CONNECTION-FLOW.md`](IOS-NATIVE-CONNECTION-FLOW.md). Do not silently convert, regenerate, or overwrite either key role. In particular, never replace the stable device key with a newly generated key merely because Keychain access failed.

## Reconnection and retry contract

The native-client source deliberately limits recovery:

- A normal saved connection uses a bounded dial timeout.
- Recovery is coalesced so concurrent foreground/WebView events do not create a storm of parallel connections.
- A disconnected room may be looked up again; if the host rotated the room, a new room may be resolved.
- A room-gone result can trigger one fresh directory lookup and one replacement-room attempt within the same deadline.
- The short bounded retry sequence in `lookupSaved` is for the relay directory's temporary absence of an invitation only.
- It does **not** retry a failed peer authentication or replay an application operation.
- Suspend/close/revoke must cancel in-flight recovery and close the previous socket.

The iOS implementation must preserve these semantics. Do not add aggressive polling, infinite reconnect loops, parallel duplicate sessions, blind retries of POST requests, or automatic re-submission of Claude messages and approvals.

## Claude-account and network-egress safety

- Do not implement IP rotation, proxy hopping, account cycling, geo-spoofing, CAPTCHA automation, rate-limit evasion, or any mechanism intended to bypass Claude or Anthropic controls.
- Do not change the desktop's configured network/proxy route as a side effect of pairing the phone.
- Do not route the phone's unrelated system traffic through the Cage tunnel.
- Do not create a second hidden Claude login or copy session cookies between devices.
- Preserve the existing Claude account lock/desktop-only checks and host-side session ownership.
- Show explicit, truthful connection states: relay reachable, room discovered, peer authenticated, host authorized, workbench ready. A successful WebSocket alone is not proof that the Claude session is authorized.
- On HTTP 423/locked, access-denied, host-pin mismatch, expired invitation, or revoked-device results, stop the relevant operation and show the actual error. Do not retry around it.
- Keep secrets out of diagnostics. Log event categories and non-sensitive correlation IDs only; never log pairing JSON, private seeds, lookup tokens, room tokens, cookies, authorization headers, prompt bodies, or full connection files.

## Required compatibility tests before an iOS feature can be marked implemented

| Area | Required proof |
|---|---|
| Pairing | Valid QR/manual pairing, expiry rejection, wrong relay rejection, wrong host pin rejection, one-time bootstrap semantics |
| Identity | Stable device fingerprint across app restarts; private key remains non-exportable where the native signer path is used; no silent identity reset |
| TLS / peer trust | Correct host accepted; wrong or changed host pin rejected; relay cannot impersonate the host |
| Relay | Official and explicitly configured self-hosted relay origins handled exactly as the desktop settings specify; malformed/non-HTTPS origins rejected |
| Saved connection | Keychain persistence, fresh room lookup, host restart, relay restart, app foreground after suspension |
| Recovery | Room rotation recovery; no authentication retry; no duplicate prompt/approval/file-write replay; cancellation on close/revoke |
| Authorization | Locked account, desktop-only restriction, project allowlist, endpoint allowlist, approvals, and device revocation all enforced by host |
| WebView boundary | Exact local entry origin only; credentials and signer never exposed to JavaScript; no broad cookie or arbitrary URL bridge |
| Diagnostics | Redaction tests for every credential type and sensitive request body |
| Regression | Existing desktop connection, relay, proxy, CLI, and mobile-pair tests remain unchanged and pass |

## Feature status rule

Until the above tests pass against the actual Go host and the iOS binary, the feature status must remain `adapterRequired`, `notAudited`, or `platformLimited` as appropriate. Never mark tunnel, pairing, saved host, reconnect, Claude CLI, or browser access as `implemented` based only on a Swift model or mock screen.

## Release gate

No production IPA and no migration of the user's existing pairing should happen until:

1. The selected native integration path is confirmed against the current host source.
2. Protocol-level tests pass on the same commit used for the IPA.
3. An end-to-end test covers host restart, relay restart, sleep/wake, revoked trust, and wrong host identity.
4. No desktop source, desktop settings, existing pairing record, or current user identity has been modified by the iOS port.
5. The app clearly distinguishes a transport connection from an authorized Claude workbench session.

If any test fails or cannot be run, report it as an unresolved release blocker. Do not weaken the test to make the build green.
