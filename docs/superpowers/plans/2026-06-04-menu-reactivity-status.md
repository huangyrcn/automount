# Menu Bar Reactivity & Status Feedback Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the KeyMount menu bar UI reactive, with clear per-share status labels, a dynamic menu-bar icon, and a "Fix Mounts" button that provides feedback on failure.

**Architecture:** Add `Combine` forwarding from `MountCoordinator.objectWillChange` → `AppModel.objectWillChange` to drive SwiftUI re-renders. Extend `reconcile()` to accept a `ReconcileReason` and return a `ReconcileResult`. Replace glyph icons with text labels. Derive the menu-bar SF Symbol from aggregated state.

**Tech Stack:** Swift 5.9, SwiftUI, Combine, Swift Testing (`import Testing` / `@Test` / `#expect`)

> **Note:** Tests use the Swift Testing framework (`import Testing`). Running them requires Xcode (not just Command Line Tools). Use `xcodebuild test -scheme KeyMountKit -destination 'platform=macOS'` or `swift test` with Xcode's toolchain selected.

---

## File Structure

| Action | File | Responsibility |
|---|---|---|
| Modify | `Sources/KeyMountKit/MountCoordinator.swift` | Add `ReconcileReason`, `ReconcileResult`; change `reconcile()` signature; add manual-mode authFailed unlatching; collect results |
| Modify | `Sources/keymount/KeyMountApp.swift` | Add Combine subscription; add `menuBarIcon` computed property |
| Modify | `Sources/keymount/MenuContentView.swift` | Replace `glyph()` with text labels; fix server row; rename button |
| Modify | `Tests/KeyMountKitTests/MountCoordinatorTests.swift` | Add tests for `ReconcileResult`, manual authFailed unlatch, reason parameter |

---

### Task 1: Add ReconcileReason and ReconcileResult types

**Files:**
- Modify: `Sources/KeyMountKit/MountCoordinator.swift:1-23` (add types before the class)

- [ ] **Step 1: Write the failing test**

Add to `Tests/KeyMountKitTests/MountCoordinatorTests.swift`:

```swift
@MainActor
@Test func reconcileReturnsEmptyResultWhenNothingToDo() async {
    let (coord, _, reach, _) = makeCoordinator()
    reach.results["s"] = false
    let result = await coord.reconcile()
    #expect(result.recovered.isEmpty)
    #expect(result.failed.isEmpty)
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test`
Expected: FAIL — `reconcile()` returns `Void`, not `ReconcileResult`

- [ ] **Step 3: Write minimal implementation**

At the top of `Sources/KeyMountKit/MountCoordinator.swift`, before the class declaration, add:

```swift
public enum ReconcileReason { case automatic, manual }

public struct ReconcileResult: Sendable {
    public var recovered: [String] = []
    public var failed: [(name: String, reason: String)] = []
    public init() {}
}
```

- [ ] **Step 4: Run test to verify it still fails (signature mismatch)**

Run: `swift test`
Expected: FAIL — `reconcile()` still returns `Void`, test expects `ReconcileResult`

- [ ] **Step 5: Commit types only**

```bash
git add Sources/KeyMountKit/MountCoordinator.swift
git commit -m "Add ReconcileReason and ReconcileResult types"
```

---

### Task 2: Change reconcile() signature and collect results

**Files:**
- Modify: `Sources/KeyMountKit/MountCoordinator.swift:42-49` (reconcile method)
- Modify: `Sources/KeyMountKit/MountCoordinator.swift:52-79` (reconcileOnce method)
- Modify: `Sources/KeyMountKit/MountCoordinator.swift:95-107` (reconcileMount method)
- Modify: `Sources/KeyMountKit/MountCoordinator.swift:109-127` (performMount method)

- [ ] **Step 1: Write the failing test**

Add to `Tests/KeyMountKitTests/MountCoordinatorTests.swift`:

```swift
@MainActor
@Test func reconcileResultReportsRecovery() async {
    let (coord, _, reach, _) = makeCoordinator()
    reach.results["s"] = true
    let result = await coord.reconcile()
    #expect(result.recovered == ["M"])
    #expect(result.failed.isEmpty)
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test`
Expected: FAIL — `reconcile()` returns `Void`

- [ ] **Step 3: Change reconcile() signature and internal plumbing**

In `Sources/KeyMountKit/MountCoordinator.swift`, replace the `reconcile()` method:

```swift
public func reconcile(reason: ReconcileReason = .automatic) async -> ReconcileResult {
    if reconciling { redoRequested = true; return ReconcileResult() }
    reconciling = true
    defer { reconciling = false }
    var result = ReconcileResult()
    repeat {
        redoRequested = false
        let pass = await reconcileOnce(reason: reason)
        result.recovered.append(contentsOf: pass.recovered)
        result.failed.append(contentsOf: pass.failed)
    } while redoRequested
    return result
}
```

Change `reconcileOnce()` to accept `reason` and return `ReconcileResult`:

```swift
private func reconcileOnce(reason: ReconcileReason) async -> ReconcileResult {
    var result = ReconcileResult()

    // Manual mode: temporarily unlatch authFailed so credentials are retried.
    if reason == .manual {
        for (id, state) in serverStates where state == .authFailed {
            serverStates[id] = .unknown
            clearErrorGuard(id)
        }
    }

    for server in config.servers {
        let mounts = config.mounts.filter { $0.serverId == server.id && $0.enabled }

        let up = await reachability.probe(server)
        if !up {
            serverStates[server.id] = .offline
            await handleOffline(mounts)
            continue
        }

        if serverStates[server.id]?.blocksMounts == true { continue }

        guard let password = (try? credentials.get(for: server)) ?? nil else {
            serverStates[server.id] = .authFailed
            emitErrorOnce(server.id, "\(server.name): missing credential")
            for spec in mounts { result.failed.append((name: spec.name, reason: "missing credential")) }
            continue
        }
        serverStates[server.id] = .online
        for spec in mounts {
            let mountResult = await reconcileMount(spec, server, password)
            switch mountResult {
            case .recovered: result.recovered.append(spec.name)
            case .failed(let r): result.failed.append((name: spec.name, reason: r))
            case .noop: break
            }
        }
    }
    return result
}
```

Add a private enum for mount-level result:

```swift
private enum MountReconcileResult {
    case recovered
    case failed(String)
    case noop
}
```

Change `reconcileMount()` to return `MountReconcileResult`:

```swift
private func reconcileMount(_ spec: MountSpec, _ server: ServerProfile,
                           _ password: String) async -> MountReconcileResult {
    // Server came back: clear any deadPending without unmounting if still healthy.
    if case .deadPending = mountStates[spec.id], mounter.isMounted(spec) {
        if await mounter.isHealthy(spec) { mountStates[spec.id] = .mounted; return .noop }
    }
    if mounter.isMounted(spec) {
        if await mounter.isHealthy(spec) { mountStates[spec.id] = .mounted; return .noop }
        mountStates[spec.id] = .stale
        try? await mounter.unmount(spec, force: true)
    }
    return await performMount(spec, server, password)
}
```

Change `performMount()` to return `MountReconcileResult`:

```swift
private func performMount(_ spec: MountSpec, _ server: ServerProfile,
                         _ password: String) async -> MountReconcileResult {
    mountStates[spec.id] = .mounting
    do {
        try await mounter.mount(spec, on: server, password: password)
        mountStates[spec.id] = .mounted
        clearErrorGuard(spec.id); clearErrorGuard(server.id)
        return .recovered
    } catch MountFailure.auth {
        serverStates[server.id] = .authFailed
        mountStates[spec.id] = .unmounted
        emitErrorOnce(server.id, "\(server.name): bad credentials")
        return .failed("bad credentials")
    } catch MountFailure.reason(let r) {
        mountStates[spec.id] = .mountError(r)
        emitErrorOnce(spec.id, "\(spec.name): \(r)")
        return .failed(r.description)
    } catch {
        mountStates[spec.id] = .mountError(.mountFailed)
        emitErrorOnce(spec.id, "\(spec.name): mount failed")
        return .failed("mount failed")
    }
}
```

- [ ] **Step 4: Update existing callers of reconcile() that ignore the return value**

In `Sources/KeyMountKit/MountCoordinator.swift`, no internal callers pass `reason`, so no changes needed there. The `@discardableResult` annotation is NOT added — we want callers to be intentional.

In `Sources/keymount/KeyMountApp.swift`, all existing `await coordinator.reconcile()` calls return `Void` implicitly because of the default parameter. After the signature change, these lines need to add `_ =` to suppress the unused-result warning. Update each `reconcile()` call in `start()`:

Line 25: `Task { _ = await coordinator.reconcile() }`

Line 33: `_ = await self.coordinator.reconcile()`

Line 42: `_ = await self.coordinator.reconcile()`

Line 49: `Task { @MainActor in _ = await self?.coordinator.reconcile() }`

Line 56: `_ = await self.coordinator.reconcile()`

Line 63: `Task { _ = await coordinator.reconcile() }`

- [ ] **Step 5: Run test to verify it passes**

Run: `swift test`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add Sources/KeyMountKit/MountCoordinator.swift Sources/keymount/KeyMountApp.swift
git commit -m "Change reconcile() to return ReconcileResult with reason parameter"
```

---

### Task 3: Test and implement manual-mode authFailed unlatch

**Files:**
- Modify: `Tests/KeyMountKitTests/MountCoordinatorTests.swift`
- (Implementation already in Task 2 Step 3)

- [ ] **Step 1: Write the failing test**

Add to `Tests/KeyMountKitTests/MountCoordinatorTests.swift`:

```swift
@MainActor
@Test func manualReconcileRetriesAuthFailed() async {
    let (coord, mounter, reach, _) = makeCoordinator()
    reach.results["s"] = true
    mounter.failMountWith = .auth
    let result1 = await coord.reconcile(reason: .automatic)
    #expect(coord.serverStates["s"] == .authFailed)
    #expect(result1.failed.map(\.name) == ["M"])

    // Automatic reconcile skips the latched server:
    mounter.failMountWith = nil
    let result2 = await coord.reconcile(reason: .automatic)
    #expect(result2.failed.isEmpty)
    #expect(mounter.mountCalls.isEmpty)  // never retried

    // Manual reconcile unlatches and retries — now succeeds:
    let result3 = await coord.reconcile(reason: .manual)
    #expect(mounter.mountCalls.map(\.id) == ["m"])
    #expect(coord.mountStates["m"] == .mounted)
    #expect(result3.recovered == ["M"])
    #expect(result3.failed.isEmpty)
}

@MainActor
@Test func manualReconcileReLatchesOnPersistentAuthFailure() async {
    let (coord, mounter, reach, _) = makeCoordinator()
    reach.results["s"] = true
    mounter.failMountWith = .auth

    let result1 = await coord.reconcile(reason: .automatic)
    #expect(coord.serverStates["s"] == .authFailed)

    // Manual reconcile retries but creds are still bad → re-latches:
    let result2 = await coord.reconcile(reason: .manual)
    #expect(coord.serverStates["s"] == .authFailed)
    #expect(result2.failed.map(\.name) == ["M"])
}
```

- [ ] **Step 2: Run tests to verify they pass**

Run: `swift test`
Expected: PASS — the implementation was already in Task 2 Step 3

- [ ] **Step 3: Commit**

```bash
git add Tests/KeyMountKitTests/MountCoordinatorTests.swift
git commit -m "Add tests for manual reconcile authFailed unlatch and re-latch"
```

---

### Task 4: Test and implement reconcileResult for error cases

**Files:**
- Modify: `Tests/KeyMountKitTests/MountCoordinatorTests.swift`

- [ ] **Step 1: Write tests for result reporting on various failure types**

Add to `Tests/KeyMountKitTests/MountCoordinatorTests.swift`:

```swift
@MainActor
@Test func reconcileResultReportsMountError() async {
    let (coord, mounter, reach, _) = makeCoordinator()
    reach.results["s"] = true
    mounter.failMountWith = .reason(.shareNotFound)
    let result = await coord.reconcile()
    #expect(result.recovered.isEmpty)
    #expect(result.failed.count == 1)
    #expect(result.failed[0].name == "M")
    #expect(result.failed[0].reason == "share not found")
}

@MainActor
@Test func reconcileResultReportsMissingCredential() async {
    let server = ServerProfile(id: "s", name: "S", host: "h", username: "u")
    let spec = MountSpec(id: "m", serverId: "s", name: "M", share: "sh", mountPoint: "~/m")
    let config = Config(servers: [server], mounts: [spec])
    let mounter = FakeMounter(); let reach = FakeReachability(); reach.results["s"] = true
    let creds = InMemoryCredentialStore()  // no credential set
    let coord = MountCoordinator(config: config, mounter: mounter, reachability: reach,
        credentials: creds, settings: AppSettings(defaults: UserDefaults(suiteName: "mc-\(UUID())")!))
    let result = await coord.reconcile()
    #expect(result.failed.count == 1)
    #expect(result.failed[0].reason == "missing credential")
}
```

- [ ] **Step 2: Run tests to verify they pass**

Run: `swift test`
Expected: PASS

- [ ] **Step 3: Commit**

```bash
git add Tests/KeyMountKitTests/MountCoordinatorTests.swift
git commit -m "Add tests for ReconcileResult error reporting"
```

---

### Task 5: Add reactivity — AppModel forwards coordinator changes

**Files:**
- Modify: `Sources/keymount/KeyMountApp.swift:1-65`

- [ ] **Step 1: Add Combine import and cancellables**

At the top of `Sources/keymount/KeyMountApp.swift`, add:

```swift
import Combine
```

In `AppModel`, add the cancellables property:

```swift
private var cancellables = Set<AnyCancellable>()
```

In `init()`, after `coordinator.onError = { Notifier.postError($0) }`, add:

```swift
coordinator.objectWillChange
    .sink { [weak self] _ in self?.objectWillChange.send() }
    .store(in: &cancellables)
```

- [ ] **Step 2: Build to verify compilation**

Run: `swift build`
Expected: BUILD SUCCEEDED

- [ ] **Step 3: Commit**

```bash
git add Sources/keymount/KeyMountApp.swift
git commit -m "Forward coordinator objectWillChange to AppModel for reactivity"
```

---

### Task 6: Add menuBarIcon computed property to AppModel

**Files:**
- Modify: `Sources/keymount/KeyMountApp.swift`

- [ ] **Step 1: Add computed property**

In `AppModel`, add:

```swift
var menuBarIcon: String {
    let states = coordinator.mountStates.values
    let serverStates = coordinator.serverStates.values
    let hasError = states.contains { state in
        switch state {
        case .mounting, .deadPending, .stale, .mountError: return true
        case .unmounted: return true  // unmounted while something could be mounted
        case .mounted: return false
        }
    } || serverStates.contains { $0 == .authFailed }

    // If there's any abnormal state, show warning icon.
    if hasError { return "externaldrive.badge.exclamationmark" }

    // All mounted and healthy.
    if states.allSatisfy({ $0 == .mounted }) && !states.isEmpty { return "externaldrive.connected.to.line.below" }

    // Idle — no mounts or all unmounted with no errors.
    return "externaldrive"
}
```

- [ ] **Step 2: Wire into MenuBarExtra**

In `KeyMountApp.body`, change:

```swift
MenuBarExtra("KeyMount", systemImage: "externaldrive.connected.to.line.below") {
```

to:

```swift
MenuBarExtra("KeyMount", systemImage: model.menuBarIcon) {
```

- [ ] **Step 3: Build to verify compilation**

Run: `swift build`
Expected: BUILD SUCCEEDED

- [ ] **Step 4: Commit**

```bash
git add Sources/keymount/KeyMountApp.swift
git commit -m "Add dynamic menu-bar icon based on mount state"
```

---

### Task 7: Replace glyph() with text labels in MenuContentView

**Files:**
- Modify: `Sources/keymount/MenuContentView.swift:8-14` (glyph function)
- Modify: `Sources/keymount/MenuContentView.swift:20-22` (server row)
- Modify: `Sources/keymount/MenuContentView.swift:23-25` (share row)
- Modify: `Sources/keymount/MenuContentView.swift:31` (button)

- [ ] **Step 1: Replace the glyph() function**

Replace the `glyph()` function with a `label()` function:

```swift
private func label(_ id: String) -> String {
    switch model.coordinator.mountStates[id] {
    case .mounted: return "✓"
    case .mounting: return "⏳"
    case .deadPending: return "⏳"
    case .stale: return "↻"
    case .mountError(let reason): return "✗"
    default: return "○"
    }
}

private func detail(_ id: String) -> String? {
    switch model.coordinator.mountStates[id] {
    case .deadPending: return "reconnecting"
    case .stale: return "stale"
    case .mountError(let reason): return reason.description
    default: return nil
    }
}
```

- [ ] **Step 2: Update the server row**

Replace the server `Text` line:

```swift
let stateText: String
if auth { stateText = "✗ Bad credentials" }
else if online { stateText = "Online" }
else if model.coordinator.serverStates[server.id] == .unknown { stateText = "Checking…" }
else { stateText = "Offline" }
Text("\(server.name) — \(stateText)")
```

- [ ] **Step 3: Update the share row**

Replace the share `Button`:

```swift
Button {
    if let d = detail(spec.id) {
        Text("\(label(spec.id)) \(spec.name) (\(d))")
    } else {
        Text("\(label(spec.id)) \(spec.name)")
    }
} action: {
    NSWorkspace.shared.open(
        URL(fileURLWithPath: (spec.mountPoint as NSString).expandingTildeInPath))
}
```

Wait — the existing Button uses `Button("\(glyph(spec.id)) \(spec.name)") { ... }` where the string is the label and the trailing closure is the action. The new version needs to be:

```swift
Button {
    NSWorkspace.shared.open(
        URL(fileURLWithPath: (spec.mountPoint as NSString).expandingTildeInPath))
} label: {
    if let d = detail(spec.id) {
        Text("\(label(spec.id)) \(spec.name) (\(d))")
    } else {
        Text("\(label(spec.id)) \(spec.name)")
    }
}
```

- [ ] **Step 4: Rename the button**

Replace:

```swift
Button("Remount All") { Task { await model.coordinator.reconcile() } }
```

with:

```swift
Button("Fix Mounts") {
    Task {
        let result = await model.coordinator.reconcile(reason: .manual)
        if !result.failed.isEmpty {
            let msg = result.failed.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
            Notifier.postError("Fix Mounts:\n\(msg)")
        }
    }
}
```

- [ ] **Step 5: Build to verify compilation**

Run: `swift build`
Expected: BUILD SUCCEEDED

- [ ] **Step 6: Commit**

```bash
git add Sources/keymount/MenuContentView.swift
git commit -m "Replace glyph icons with text labels, rename Remount All to Fix Mounts with feedback"
```

---

### Task 8: Run full test suite and verify build

**Files:**
- No changes

- [ ] **Step 1: Run all tests**

Run: `swift test`
Expected: All tests PASS

- [ ] **Step 2: Build the full app**

Run: `swift build`
Expected: BUILD SUCCEEDED

- [ ] **Step 3: Review the complete diff**

Run: `git diff main~1..HEAD --stat`

Verify all modified files are as expected:
- `Sources/KeyMountKit/MountCoordinator.swift`
- `Sources/keymount/KeyMountApp.swift`
- `Sources/keymount/MenuContentView.swift`
- `Tests/KeyMountKitTests/MountCoordinatorTests.swift`
