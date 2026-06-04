# Follow-up: Replace ad-hoc signing with a stable local self-signed identity

Status: IMPLEMENTED 2026-06-04 (Makefile SIGN_IDENTITY + README "Stable local
signing"). Remaining for the user: create the local certificate once and build
with it (see README). This file is kept as the rationale/record.

## Problem
The Makefile signs `KeyMount.app` ad-hoc (`codesign --sign -`). Ad-hoc uses the
`-` pseudo-identity and produces no stable code-signing identity, so the app's
`cdhash` changes on every rebuild/re-sign. TCC and Keychain identify the app by
that signature, so **every `make sign` (and every `brew upgrade`) looks like a
brand-new app** — previously granted Keychain / TCC / Full Disk Access / Network
Volumes approvals fall out of sync and must be re-authorized by hand. This was
hit repeatedly during the 2026-06-04 real-NAS manual verify.

## Goal
Let local development / source-build installs use a **stable local self-signed
code-signing identity** so authorizations persist across rebuilds.

## Acceptance criteria
- Makefile supports a `SIGN_IDENTITY` parameter, e.g.
  `make app SIGN_IDENTITY="KeyMount Local Code Signing"`.
- If `SIGN_IDENTITY` is empty, fall back to ad-hoc signing (current behavior) —
  no regression for users who don't set it.
- README documents how to create a local self-signed Code Signing certificate
  (Keychain Access → Certificate Assistant → Create a Certificate, type
  "Code Signing", self-signed) and how to pass it via `SIGN_IDENTITY`.
- README explains the tradeoff: ad-hoc signing forces Keychain/TCC/FDA re-auth
  on every rebuild; a stable local identity keeps a consistent cdhash so those
  approvals stick for local/self-use.

## Explicit non-goals
- Do NOT introduce an Apple Developer ID.
- Do NOT introduce notarization.
- Do NOT change the free source-build / Homebrew distribution route.

## Pointers
- `Makefile` `sign:` target (currently `codesign --force --deep --sign -`).
- README "Known permissions note"; spec §11a (macOS permissions / TCC).
- Verified root cause: ad-hoc cdhash changes per build → TCC/Keychain re-auth.
