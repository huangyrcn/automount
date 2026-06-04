# KeyMount — Design Spec

- **Date:** 2026-06-04
- **Status:** Approved design, pre-implementation
- **Bundle ID:** `com.ray.keymount`
- **Keychain service:** `KeyMount`
- **Config dir:** `~/Library/Application Support/KeyMount/`

## 1. Goal

A non-sandboxed macOS menu-bar app that keeps a configurable set of SMB
shares mounted at user-chosen local paths. Passwords live **only** in the
login Keychain — never in JSON, plist, command-line args, or `nsmb.conf`.
Each share auto-mounts whenever its NAS is reachable and is cleaned up when
the NAS goes away, so the user never hits a hung Finder on a stale mount.
Runs at login, no separate daemon, no root.

This replaces `autofs`, whose core weakness is that it cannot handle
interactive credentials securely.

## 2. Scope

**In (v1):**
- Multiple SMB shares across one or more NAS servers.
- Two-layer config: `ServerProfile` (NAS) + `MountSpec` (share → mountpoint).
- One credential per NAS/user, stored in Keychain.
- Auto-mount on reachability; hybrid debounced watchdog cleanup on loss.
- Menu-bar UI grouped by NAS; Preferences as a Servers→Shares tree.
- Error-only system notifications.
- Launch at login via `SMAppService`.
- Distribution as a Homebrew from-source formula in a custom tap.

**Out (v1, explicitly deferred):**
- WebDAV / NFS / AFP protocols.
- Per-share credentials (a share needing a different login than its NAS).
- Multiple user profiles / config sets.
- Menu-bar throughput graphs or transfer stats.
- Notarized DMG / Mac App Store distribution (zero-code add later via CI).

## 3. Platform & runtime

- **Minimum:** macOS 13 Ventura — the floor for both `MenuBarExtra` and
  `SMAppService`.
- **Sandbox:** none. NetFS mounting to arbitrary paths + login-item agent +
  force-unmount are incompatible with the App Store sandbox.
- **Privileges:** user-level only. Mountpoints live under `$HOME`; no root.

## 4. Data model

Two layers — a NAS and the shares under it — so `host`, `username`,
reachability, and credential are stored once per server, not per share.

### `ServerProfile`
| field | type | notes |
|---|---|---|
| `id` | String | stable key referenced by mounts (e.g. `home-nas`) |
| `name` | String | display name ("Home NAS") |
| `host` | String | hostname or IP (`nas.local`, `192.168.3.2`) |
| `port` | Int | default `445` |
| `username` | String | SMB user; part of the Keychain account key |

### `MountSpec`
| field | type | notes |
|---|---|---|
| `id` | String | stable key (e.g. `workspace`) |
| `serverId` | String | references `ServerProfile.id` |
| `name` | String | display name ("Workspace") |
| `share` | String | SMB share name on the NAS |
| `mountPoint` | String | local path; `~` expanded at use |
| `enabled` | Bool | whether KeyMount manages this share |

`MountSpec` carries **no** host/username/password. A dangling `serverId`
(server deleted, mount orphaned) is surfaced as a config-validation warning,
and the mount is skipped until repaired.

### Storage
- `Config { servers: [ServerProfile], mounts: [MountSpec] }` →
  `~/Library/Application Support/KeyMount/config.json` (Codable, pretty-printed).
- Global settings (timings, open-at-login) → `UserDefaults`.
- Passwords → Keychain only.

### Credentials (Keychain)
- One generic-password item **per server/user**, reused by all its shares.
- service `KeyMount`, account `smb:<username>@<host>:<port>`
  (e.g. `smb:ray@nas.local:445`). `host:port` is the complete SMB endpoint, so
  this disambiguates two SMB endpoints on the same host.
- Changing a server's `host`, `port`, or `username` changes the account key, so
  v1 requires the user to re-enter the password after such an edit. Automatic
  credential migration (rename the old Keychain item) is deferred.
- Deleting a server cascades: confirm → remove its shares → delete its
  Keychain item.
- **v1 assumption (conscious):** one credential per NAS/user. A share needing
  a *different* login than its NAS is out of scope.

## 5. Architecture

A small set of single-purpose units. The three side-effecting boundaries are
protocols so the coordinator's decision logic is unit-testable with fakes; the
real implementations are validated manually against a NAS.

| Unit | Responsibility | Depends on |
|---|---|---|
| `ServerProfile`, `MountSpec`, `Config` | Codable models | — |
| `ConfigStore` | load/save `Config` ↔ JSON; validate refs | FileManager |
| `CredentialStore` (protocol) | get/set/delete password by server key | — |
| `KeychainCredentialStore` | Keychain Services impl | Security.framework |
| `Reachability` (protocol) | link state + per-server `host:port` probe | — |
| `NetworkReachability` | `NWPathMonitor` + `NWConnection` TCP probe | Network.framework |
| `Mounter` (protocol) | mount / unmount / isMounted / isHealthy | — |
| `NetFSMounter` | `NetFSMountURLAsync` + `unmount(2)` impl | NetFS, system |
| `ServerState`, `MountState` | status enums + transitions (pure) | — |
| `MountCoordinator` | the brain: triggers → reconcile + watchdog | the 3 protocols |
| `AppSettings` | global knobs (timings, open-at-login) | UserDefaults |
| `LoginItem` | register/unregister login item | SMAppService |
| `MenuBarController` | render menu from coordinator state | SwiftUI |
| `PreferencesView` | edit servers/shares tree + globals | SwiftUI |

`MountCoordinator` owns `[ServerProfile]`/`[MountSpec]` + per-entity state and
publishes it (ObservableObject) to the UI. It holds `Mounter`, `Reachability`,
`CredentialStore` as injected protocols. State lives on `@MainActor`; mount
operations run off-main and post results back.

## 6. Behavior

### Triggers → `reconcile()`
Four events wake the coordinator; each runs one `reconcile()` pass:
1. **App launch.**
2. **`NWPathMonitor` becomes `.satisfied`** — after a **3s settle delay** (Wi-Fi
   associates before DNS/routing is usable).
3. **Wake from sleep** — `NSWorkspace.didWakeNotification`.
4. **Periodic tick** — every **30s**; doubles as the health check.

All four coalesce: a reconcile already in flight is not re-entered; a trigger
arriving during one sets a "redo" flag handled when it finishes.

### `reconcile()` — loop servers, then their shares
For each `ServerProfile`:
1. **Probe** `host:port` once (TCP-445 connect, ~2s timeout). Sets `ServerState`.
2. If **offline** → every mounted share under it → `deadPending` (start/continue
   the watchdog debounce). Skip to next server.
3. If **online** → fetch the server credential once.
   - credential missing → server `authFailed`, all its shares idle, notify once.
4. For each **enabled** `MountSpec` under an online server:
   - `unmounted` → mount.
   - `mounted` + healthy → nothing.
   - `mounted` + stale (statfs/stat fails though server is up) → force-unmount,
     remount.
   - `mountError` (share-scoped) → retry on this pass.

### Hybrid debounced watchdog (the stale-mount cleanup)
When a server goes offline, its mounted shares are not unmounted immediately —
they enter `deadPending` with a timestamp. Force-unmount fires only once a share
has been `deadPending` for **> 20s** (the debounce window) AND the server is
still unreachable. If the server returns first, the next reconcile re-checks
health and clears `deadPending` without unmounting. This avoids twitching on
brief Wi-Fi blips while still cleaning up a truly-gone NAS before Finder hangs.

### State enums
- **`ServerState`**: `unknown · online · offline · authFailed`
- **`MountState`**: `unmounted · mounting · mounted · stale · deadPending · mountError(reason)`
  where `reason ∈ { shareNotFound, accessDenied, mountpointBusy, mountFailed }`

Server-level `authFailed` blocks **all** shares on that NAS (one shared
credential). Share-level `mountError` affects only that one share.

### Mountpoint handling
- Missing → create the directory (and parents) before mounting.
- Exists, empty, not a mount → use it.
- Exists, **non-empty**, not a mount → **skip + `mountpointBusy`** (never shadow
  real files).
- After unmount, the (now-empty) mountpoint directory is **left in place and
  never auto-removed** — so a path like `~/workspace` always exists, stays
  stable for scripts and Finder, and KeyMount never risks deleting a user
  directory.

## 7. Mount engine (NetFS)

Mounting uses NetFS from the start — no `mount_smbfs` interim — because
`mount_smbfs` cannot accept a password without it appearing in process args
(`ps` leak), which violates the core password-hygiene goal.

- **Mount:** `NetFSMountURLAsync` with:
  - URL `smb://<host>:<port>/<share>` (username/password passed in the options
    dict, **never** in the URL).
  - `kNetFSMountAtMountDirKey` → the chosen `mountPoint` (not `/Volumes`).
  - Options to suppress UI prompts so failures surface as errors, not dialogs.
- **Unmount:** `unmount(2)`; force path uses `MNT_FORCE` for stale mounts.
- **isMounted / isHealthy (conservative):**
  - `isMounted` and the routine health check rely **only** on the mount table —
    `getmntinfo`/`statfs` — which does not touch the SMB path and cannot block
    on a dead server.
  - When a server is **unreachable, KeyMount never touches the SMB path** — no
    `stat` on the mountpoint. Such mounts are handled purely via the
    `deadPending` watchdog (§6).
  - An extra path-level health probe (a `stat`/directory read that could touch
    the share) is permitted **only when the server is confirmed reachable**.
  - **Any** check that could touch a possibly-stale SMB path MUST run in its own
    detached async task with a timeout, and MUST never block the coordinator,
    the `@MainActor`, or the menu UI. A timed-out probe is treated as
    "unhealthy → force-unmount + remount", never as a hang.
- The C-bridge lives entirely inside `NetFSMounter`; the rest of the app sees
  only the `Mounter` protocol. NetFS result codes are mapped to
  `mountError(reason)` / `authFailed` there.

## 8. UI

### Menu bar (`MenuBarExtra`, `LSUIElement`)
Status icon is an SF Symbol; the menu groups shares under their NAS:

```
KeyMount
────────────────────
Home NAS                 ● Online
  ● Workspace            Mounted        ▸ Mount · Unmount · Open in Finder
  ○ Datasets             Unmounted      ▸ …
  ⚠︎ Media               Access denied  ▸ …
  Mount all on Home NAS
  Remount all on Home NAS
────────────────────
Mount All
Remount All
Preferences…
Open at login          ✓
Quit
```

Glyphs: `●` mounted · `○` unmounted · `…` working · `⚠︎` error. A server-level
`authFailed` shows on the **server** row ("Home NAS — Bad credentials") and a
"Re-enter password…" action jumping to Preferences; share-scoped errors show on
the share row.

### Preferences (SwiftUI window)
A Servers→Shares tree: add a NAS (name, host, port, username, password→Keychain),
then add shares under it (name, share, mountPoint, enabled), plus the
open-at-login toggle. The timing knobs (retry/health tick 30s, watchdog
debounce 20s, network settle 3s) live in `AppSettings`/`UserDefaults` with
fixed defaults in v1; Preferences does not yet expose editors for them.
User-editable timings are a planned Advanced Preferences follow-up.

## 9. Notifications (errors only)

`UserNotifications`, one-time permission prompt. Posts **only** when KeyMount
needs the user: server `authFailed` (bad/missing credential) and persistent
`mountError` despite a reachable server. Routine mount/unmount are silent — for
an auto-mounter, success should be invisible. Each error notifies once per
state entry, not on every reconcile tick.

## 10. Autostart & packaging

- **Login item:** `SMAppService.mainApp` register/unregister, toggled from the
  menu and Preferences. A `LaunchAgent` plist is documented as a fallback if
  ad-hoc signing ever makes `SMAppService` fussy.
- **Repo:** a Swift Package (`Package.swift`), executable target.
- **Bundle:** a `Makefile` assembles the `.app` (Info.plist with `LSUIElement`,
  SF Symbol status icon, no asset catalog in v1) from `swift build` output and
  **ad-hoc signs** it (`codesign -s -`).
- **Distribution:** a from-source **Homebrew formula** in a custom tap
  (`brew tap ray/tap && brew install keymount`). The formula runs `swift build`
  + the Makefile. Locally compiled binaries are not quarantined, so the ad-hoc
  app runs without Gatekeeper blocking — no notarization, no Apple Developer
  Program. Depends only on Command Line Tools.
- **Known cost:** ad-hoc signatures change per build, so macOS asks to
  re-authorize the Keychain item once after each `brew upgrade keymount` (one
  "Always Allow" click). Not per launch or per network change. Documented in
  the README.

## 11. Testing

**Unit (pure + injected fakes):**
- `ConfigStore`: JSON round-trip in a temp dir; dangling-`serverId` validation.
- `ServerState` / `MountState`: transition correctness.
- `MountCoordinator` against fake `Mounter` / `Reachability` / `CredentialStore`:
  - mounts when server online + share unmounted;
  - never retries while server `authFailed`;
  - force-unmounts a `deadPending` share only after the debounce window, and
    **not** if the server returns first;
  - re-mounts a stale-but-reachable share;
  - one share's `mountError` doesn't block its siblings.

**Manual (against a real NAS, documented checklist):**
- NetFS mount to `~/path`; Keychain prompt + "Always Allow" then silence.
- Wi-Fi drop → debounced cleanup; reconnect → remount.
- Sleep/wake remount.
- Login-item launch after reboot.
- `brew install` / `brew upgrade` flow incl. the one-time Keychain re-auth.

## 11a. macOS permissions (TCC / network volumes)

Mounting an SMB share is privacy-sensitive on modern macOS, and the Terminal
and the GUI/login-item app run under different TCC contexts — a mount can
succeed from a Terminal that is already authorized while the menu-bar app is
denied. Symptom: `NetFSMountURLSync` returns `EPERM` / `status=1` (or blocks
waiting on an authorization prompt that never surfaces, since `LSUIElement`
agents don't reliably foreground TCC dialogs).

- The bundle declares `NSNetworkVolumesUsageDescription` so the system can
  prompt for **Network Volumes** access on the GUI path.
- Manual grant path: **System Settings → Privacy & Security → Files & Folders /
  Network Volumes**, with **Full Disk Access** as a broader fallback when the
  Network Volumes entry doesn't appear.
- **Ad-hoc / source-built caveat:** ad-hoc signing uses the `-` pseudo-identity,
  and TCC identifies an app by its `cdhash`, which changes on every rebuild/
  re-sign. So each `make sign` (and each `brew upgrade`) produces a "new" app to
  TCC, and previously granted Keychain / TCC / FDA approvals fall out of sync and
  must be re-authorized. A stable signing identity removes this (see follow-up).

## 12. Out of scope (recap)

WebDAV/NFS/AFP, per-share credentials, multiple profiles, transfer graphs,
notarized/App-Store distribution. Each is a clean future addition; none is
designed against here.
