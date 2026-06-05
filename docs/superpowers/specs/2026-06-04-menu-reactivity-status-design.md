# Menu Bar Reactivity & Status Feedback

Date: 2026-06-04

## Problem

Three interconnected UX issues in the AutoMount menu-bar app:

1. **Stale UI**: `AppModel` has no `@Published` properties and does not forward `coordinator.objectWillChange`, so SwiftUI only re-renders when the menu is opened — never mid-session.
2. **Ambiguous status icons**: Three distinct states (`.mounting`, `.deadPending`, `.stale`) share the same `…` glyph; the `.unknown` server state falsely shows as "Online"; the menu-bar icon is always the same regardless of mount health.
3. **"Remount All" is a no-op**: The button runs `reconcile()` but that skips healthy mounts and latched `authFailed` servers, producing zero user feedback.

## Design Decisions

| Decision | Choice | Rationale |
|---|---|---|
| Reactivity mechanism | Forward `coordinator.objectWillChange` to `AppModel` | Minimal change; no new reactive layer |
| Menu-bar icon | 3-state dynamic SF Symbol | Summarises overall health at a glance; too small for per-error distinction |
| Per-share status | Text labels (`✓` / `⏳` / `✗` / `○`) | Unambiguous; wider but menu width is acceptable |
| Button semantics | "Fix Mounts" — fix abnormal, leave healthy | Balances user expectation against disruption |
| Manual vs auto trigger | `ReconcileReason` enum | Separates notification policy: auto = once-only, manual = always-notify |
| authFailed in manual mode | Temporarily unlatch and retry | Lets user verify credentials via Fix Mounts without opening Preferences |

## Section 1: Reactivity Fix

`AppModel` adds a `Set<AnyCancellable>` and subscribes to `coordinator.objectWillChange` in `init`:

```swift
private var cancellables = Set<AnyCancellable>()

init() {
    // ... existing init code ...
    coordinator.objectWillChange
        .sink { [weak self] _ in self?.objectWillChange.send() }
        .store(in: &cancellables)
}
```

Effect: any `@Published` change in `MountCoordinator` drives a SwiftUI re-render of `MenuContentView`.

## Section 2: Menu-Bar Icon

Three SF Symbols selected by aggregating `mountStates` and `serverStates`:

| Condition | Icon | Meaning |
|---|---|---|
| All shares `.mounted` | `externaldrive.connected.to.line.below` | Everything healthy |
| Any share/mount in abnormal state (`.mounting`, `.deadPending`, `.stale`, `.mountError`, `.unmounted` with server online, or server `authFailed`) | `externaldrive.badge.exclamationmark` | Needs attention |
| All shares `.unmounted`, no errors, servers offline | `externaldrive` | Idle / offline |

`AppModel` gains a computed `menuBarIcon: String` derived from current coordinator state. Because of Section 1, it re-evaluates on every coordinator change.

Implementation: `MenuBarExtra("AutoMount", systemImage: model.menuBarIcon)` in `AutoMountApp`.

## Section 3: Per-Share Text Labels

Replace the `glyph()` function with a text-prefix approach:

| MountState | Display | Notes |
|---|---|---|
| `.mounted` | `✓ ShareName` | Healthy |
| `.mounting` | `⏳ ShareName` | Transient |
| `.deadPending` | `⏳ ShareName (reconnecting)` | Watchdog debounce window |
| `.stale` | `↻ ShareName (stale)` | About to be force-unmounted and remounted |
| `.mountError(reason)` | `✗ ShareName (reason)` | Specific error |
| `.unmounted` | `○ ShareName` | Not mounted, no error |

Server row fixes:

| ServerState | Before | After |
|---|---|---|
| `.unknown` | "Online" (false) | `NAS — Checking…` |
| `.online` | "Online" | `NAS — Online` |
| `.offline` | "Offline" | `NAS — Offline` |
| `.authFailed` | "Bad credentials" | `NAS — ✗ Bad credentials` |

Click behaviour unchanged: opens Finder to mount point.

## Section 4: Fix Mounts Button + Manual Notification

### New types in MountCoordinator

```swift
public enum ReconcileReason { case automatic, manual }

public struct ReconcileResult: Sendable {
    public var recovered: [String]   // share names that mounted successfully
    public var failed: [(name: String, reason: String)]  // shares that remain broken
}
```

### reconcile signature change

```swift
public func reconcile(reason: ReconcileReason = .automatic) async -> ReconcileResult
```

### Behaviour matrix

| | Automatic (tick / network / wake) | Manual (Fix Mounts) |
|---|---|---|
| Healthy shares | Skip | Skip |
| Abnormal shares | Attempt fix | Attempt fix |
| `authFailed` server | Skip (latched) | Temporarily unlatch, retry once |
| Error notification | `emitErrorOnce` (first time only) | Every failed item reported in `ReconcileResult` |

### Manual-mode authFailed handling

When `reason == .manual`, `reconcileOnce` temporarily clears `authFailed` latches before processing each server:

```swift
if reason == .manual {
    for (id, state) in serverStates where state == .authFailed {
        serverStates[id] = .unknown
        clearErrorGuard(id)
    }
}
```

If credentials still fail, the server re-enters `authFailed` via `performMount`.

### Button implementation

```swift
Button("Fix Mounts") {
    Task {
        let result = await model.coordinator.reconcile(reason: .manual)
        if !result.failed.isEmpty {
            let msg = result.failed.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
            Notifier.postError("Fix Mounts:\n\(msg)")
        }
        // success is silent
    }
}
```

### Result collection

`reconcileOnce` accumulates `ReconcileResult` as it processes each share. On `performMount` success → append to `recovered`; on any error → append to `failed`. The automatic `emitErrorOnce` path runs unchanged alongside this.

## Out of Scope

- Loading spinner on the button (NSMenu limitation)
- "Unmount all then remount" mode (too disruptive to healthy shares)
- Per-error-type click actions in menu (NSMenu buttons don't support secondary actions)
- Badge counts on menu-bar icon (not macOS convention)
- Colour-coded icons (unstable across light/dark mode)
- Real-time in-menu text updates while menu is open (NSMenu renders once)
