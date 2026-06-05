# AutoMount

Keychain-based SMB auto-mounter for macOS. Keeps your NAS shares mounted at
chosen local paths whenever the server is reachable, with passwords stored
**only** in the login Keychain — never in config files or command-line args.

## Requirements
- macOS 13 (Ventura) or later

## Install (Homebrew Cask)
```
brew tap huangyrcn/tap
brew install --cask huangyrcn/tap/automount
```
Then open **Preferences**, add your NAS (host, port, username, password →
Keychain), add its shares (share name → mount point), and toggle **Open at
login**.

> Because the build is unsigned, macOS asks you to authorize the Keychain item
> once on first launch (one "Always Allow" click). This does **not** happen on
> subsequent launches.

## Build from a clone
```
make sign        # builds, assembles AutoMount.app, ad-hoc signs it
make install     # copies to /Applications
```
By default `make sign` signs ad-hoc. For repeated local builds, prefer a stable
local signing identity so you don't have to re-authorize permissions every
rebuild — see [Stable local signing](#stable-local-signing).

## Stable local signing
Ad-hoc signing (the default) uses the `-` pseudo-identity, so the app's `cdhash`
changes on every rebuild. macOS keys Keychain and TCC (Files & Folders / Network
Volumes / Full Disk Access) approvals to that signature, so each `make sign`
looks like a new app and you must re-authorize. A **stable local self-signed
identity** keeps a consistent cdhash so approvals persist across rebuilds.

Create one once (no Apple Developer account needed). The quickest way is the
helper script, which generates the cert, imports it, and trusts it for signing:
```
bash scripts/make-local-cert.sh        # prompts once for sudo (trust step)
```
Or do it by hand in the GUI:
1. Open **Keychain Access → Certificate Assistant → Create a Certificate…**
2. Name it e.g. `AutoMount Local Code Signing`, Identity Type **Self Signed Root**,
   Certificate Type **Code Signing**, then create it.

Then build with it:
```
make sign SIGN_IDENTITY="AutoMount Local Code Signing"
```
When `SIGN_IDENTITY` is empty (the default), signing falls back to ad-hoc. A
stable local identity is for local/self-use only; it is not Developer ID and
does not enable notarized distribution. `make app` is an alias for `make sign`.

## Release
```
make dist        # builds, signs, packages dist/AutoMount.zip
make dist-sha    # prints sha256 (update the cask file before releasing)
gh release create vX.Y.Z dist/AutoMount.zip --title "AutoMount X.Y.Z"
```
After creating the release, update `sha256` in `HomebrewCask/automount.rb` with
the value from `make dist-sha`, then push the updated cask to the tap repo
(`huangyrcn/homebrew-tap`).

## How it works
A menu-bar app reconciles your shares on four triggers — launch, network
becoming available (+3s settle), wake from sleep, and a 30s tick. For each NAS
it probes `host:port` once; reachable shares are mounted via NetFS, and shares
on a NAS that has gone unreachable are force-unmounted only after a 20s debounce
(so brief Wi-Fi blips don't disturb them, but a truly-gone NAS never leaves a
hung mount). In v1 these timings use fixed defaults (read from `UserDefaults`
via `AppSettings`); Preferences exposes only the core server/share and
open-at-login controls. User-editable timings are a planned Advanced
Preferences follow-up.

## Manual test checklist
- [ ] `make sign && open ./AutoMount.app` → menu-bar icon, no Dock icon.
- [ ] Add a NAS + share in Preferences; password lands in Keychain Access under
      service `AutoMount`, account `smb:user@host:port`.
- [ ] Share mounts to its path; Keychain prompts once, then "Always Allow".
- [ ] Pull the network: within ~20s the mount is force-unmounted (no Finder hang).
- [ ] Reconnect: share remounts automatically.
- [ ] Sleep/wake: share remounts.
- [ ] Wrong password: NAS row shows "✗ Bad credentials", no retry storm, one
      error notification.
- [ ] Reboot with "Open at login" on: app relaunches and mounts.
- [ ] `brew upgrade huangyrcn/tap/automount`: one Keychain re-auth prompt, then silence.

## Known permissions note
AutoMount mounts SMB shares, which macOS treats as a privacy-sensitive
operation. The Terminal and the menu-bar app run under different permission
contexts, so a mount can succeed from one and fail from the other:

- macOS may require **Network Volumes** permission for the GUI / login-item
  path (the menu-bar app), even when mounting already works from a Terminal
  that happens to be authorized.
- If mounting works from Terminal but the menu-bar app fails with
  `EPERM` / `status=1`, grant AutoMount access in
  **System Settings → Privacy & Security → Files & Folders / Network Volumes**.
- **Full Disk Access** is a broader fallback if the Network Volumes entry does
  not appear or does not resolve the failure.
- With ad-hoc / source-built installs the code signature changes on every
  rebuild, so macOS sees a "new" app: **rebuilding or upgrading may require
  re-authorizing the Keychain and TCC (Files & Folders / Network Volumes)
  permissions.** A stable Developer ID signature would avoid this; see Scope.

## Scope (v1)
SMB only; one credential per NAS/user; no WebDAV/NFS, no per-share credentials,
no notarized distribution.
