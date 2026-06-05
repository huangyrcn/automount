# AutoMount Full Rename & Cask Distribution Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rename the entire project from KeyMount to AutoMount and set up Homebrew Cask distribution via GitHub Releases.

**Architecture:** Pure mechanical rename of all identifiers (bundle, targets, directories, types, strings), plus new Makefile targets (`dist`, `dist-sha`), a Cask file template, and README rewrite. No migration from old KeyMount data.

**Tech Stack:** Swift 5.9, SwiftUI, Swift Package Manager, Homebrew Cask, GitHub Releases

---

## File Structure

| Action | Old path | New path |
|---|---|---|
| Rename dir | `Sources/KeyMountKit/` | `Sources/AutoMountKit/` |
| Rename dir | `Sources/keymount/` | `Sources/automount/` |
| Rename dir | `Tests/KeyMountKitTests/` | `Tests/AutoMountKitTests/` |
| Rename file | `Sources/keymount/KeyMountApp.swift` | `Sources/automount/AutoMountApp.swift` |
| Delete | `HomebrewFormula/keymount.rb` | — |
| Create | — | `HomebrewCask/automount.rb` |
| Modify | `Package.swift` | — |
| Modify | `Makefile` | — |
| Modify | `Resources/Info.plist` | — |
| Modify | `.gitignore` | — |
| Modify | `README.md` | — |
| Modify | `scripts/make-local-cert.sh` | — |
| Modify | `scripts/test.sh` | — |
| Modify | `Sources/AutoMountKit/Version.swift` | — |
| Modify | `Sources/AutoMountKit/ConfigStore.swift` | — |
| Modify | `Sources/AutoMountKit/KeychainCredentialStore.swift` | — |
| Modify | `Sources/AutoMountKit/NetFSMounter.swift` | — |
| Modify | `Sources/AutoMountKit/MountCoordinator.swift` | — |
| Modify | `Sources/automount/AutoMountApp.swift` | — |
| Modify | `Sources/automount/main.swift` | — |
| Modify | `Sources/automount/MenuContentView.swift` | — |
| Modify | `Sources/automount/PreferencesView.swift` | — |
| Modify | `Sources/automount/LoginItem.swift` | — |
| Modify | `Sources/automount/Notifier.swift` | — |
| Modify | All test files in `Tests/AutoMountKitTests/` | — |
| Modify | `.claude/memory/project-goal.md` | — |
| Modify | `.claude/memory/MEMORY.md` | — |

---

### Task 1: Rename directories and Package.swift

This is the foundation — all subsequent tasks depend on the directory structure and package manifest being correct.

**Files:**
- Rename: `Sources/KeyMountKit/` → `Sources/AutoMountKit/`
- Rename: `Sources/keymount/` → `Sources/automount/`
- Rename: `Tests/KeyMountKitTests/` → `Tests/AutoMountKitTests/`
- Modify: `Package.swift`

- [ ] **Step 1: Rename directories via git mv**

```bash
git mv Sources/KeyMountKit Sources/AutoMountKit
git mv Sources/keymount Sources/automount
git mv Tests/KeyMountKitTests Tests/AutoMountKitTests
```

- [ ] **Step 2: Update Package.swift**

Replace the entire `Package.swift` with:

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AutoMount",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AutoMountKit"),
        .executableTarget(
            name: "automount",
            dependencies: ["AutoMountKit"]
        ),
        .testTarget(
            name: "AutoMountKitTests",
            dependencies: ["AutoMountKit"]
        ),
    ]
)
```

- [ ] **Step 3: Build to verify package structure resolves**

Run: `swift build 2>&1 | tail -5`
Expected: BUILD SUCCEEDED (will have import errors from source files — that's OK, we fix those next)

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "Rename package directories and Package.swift to AutoMount"
```

---

### Task 2: Rename source files and fix imports in AutoMountKit

**Files:**
- All files in `Sources/AutoMountKit/`

- [ ] **Step 1: Replace `import KeyMountKit` with `import AutoMountKit` across all source files**

No source file in `AutoMountKit` imports `KeyMountKit` (it's the library itself), but verify:

```bash
grep -rn "import KeyMountKit" Sources/AutoMountKit/
```

Expected: no matches. If there are any, replace with `import AutoMountKit`.

- [ ] **Step 2: Replace `@testable import KeyMountKit` with `@testable import AutoMountKit` in all test files**

```bash
sed -i '' 's/@testable import KeyMountKit/@testable import AutoMountKit/g' Tests/AutoMountKitTests/*.swift
```

- [ ] **Step 3: Replace `import KeyMountKit` with `import AutoMountKit` in all automount target files**

```bash
sed -i '' 's/import KeyMountKit/import AutoMountKit/g' Sources/automount/*.swift
```

- [ ] **Step 4: Build to verify imports resolve**

Run: `swift build 2>&1 | tail -5`
Expected: BUILD SUCCEEDED

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "Fix imports: KeyMountKit → AutoMountKit"
```

---

### Task 3: Rename types and string constants in source code

**Files:**
- Modify: `Sources/AutoMountKit/Version.swift`
- Modify: `Sources/AutoMountKit/ConfigStore.swift`
- Modify: `Sources/AutoMountKit/KeychainCredentialStore.swift`
- Modify: `Sources/AutoMountKit/NetFSMounter.swift`
- Modify: `Sources/AutoMountKit/MountCoordinator.swift`
- Modify: `Sources/automount/AutoMountApp.swift` (renamed from KeyMountApp.swift)
- Modify: `Sources/automount/main.swift`
- Modify: `Sources/automount/LoginItem.swift`
- Modify: `Sources/automount/Notifier.swift`

- [ ] **Step 1: Rename Version.swift enum**

In `Sources/AutoMountKit/Version.swift`, replace:

```swift
public enum KeyMount {
```

with:

```swift
public enum AutoMount {
```

- [ ] **Step 2: Rename ConfigStore.swift config path**

In `Sources/AutoMountKit/ConfigStore.swift`, line 11, replace:

```swift
self.url = base.appendingPathComponent("KeyMount/config.json")
```

with:

```swift
self.url = base.appendingPathComponent("AutoMount/config.json")
```

Also update the doc comment on line 6:

```swift
/// Default location: ~/Library/Application Support/AutoMount/config.json
```

- [ ] **Step 3: Rename KeychainCredentialStore.swift service constant**

In `Sources/AutoMountKit/KeychainCredentialStore.swift`, line 5, replace:

```swift
public static let service = "KeyMount"
```

with:

```swift
public static let service = "AutoMount"
```

- [ ] **Step 4: Replace NSLog prefixes in NetFSMounter.swift**

In `Sources/AutoMountKit/NetFSMounter.swift`, replace all 5 occurrences of `KeyMount:` with `AutoMount:` in NSLog calls:

```bash
sed -i '' 's/NSLog("KeyMount:/NSLog("AutoMount:/g' Sources/AutoMountKit/NetFSMounter.swift
```

- [ ] **Step 5: Replace NSLog prefix in LoginItem.swift**

In `Sources/automount/LoginItem.swift`, replace:

```swift
NSLog("KeyMount: login item toggle failed: \(error)")
```

with:

```swift
NSLog("AutoMount: login item toggle failed: \(error)")
```

- [ ] **Step 6: Rename KeyMountApp struct and UI strings in AutoMountApp.swift**

First rename the file:

```bash
git mv Sources/automount/KeyMountApp.swift Sources/automount/AutoMountApp.swift
```

Then in `Sources/automount/AutoMountApp.swift`, make these replacements:
- `struct KeyMountApp: App` → `struct AutoMountApp: App`
- `MenuBarExtra("KeyMount"` → `MenuBarExtra("AutoMount"`
- `Window("KeyMount Preferences"` → `Window("AutoMount Preferences"`

- [ ] **Step 7: Update main.swift**

In `Sources/automount/main.swift`, replace:

```swift
KeyMountApp.main()
```

with:

```swift
AutoMountApp.main()
```

- [ ] **Step 8: Update Notifier.swift title**

In `Sources/automount/Notifier.swift`, replace:

```swift
content.title = "KeyMount"
```

with:

```swift
content.title = "AutoMount"
```

- [ ] **Step 9: Build and run tests**

Run: `swift build 2>&1 | tail -5`
Expected: BUILD SUCCEEDED

Run: `swift test 2>&1 | tail -5`
Expected: all 42 tests PASS

- [ ] **Step 10: Commit**

```bash
git add -A && git commit -m "Rename types and string constants: KeyMount → AutoMount"
```

---

### Task 4: Update build system files

**Files:**
- Modify: `Makefile`
- Modify: `Resources/Info.plist`
- Modify: `.gitignore`
- Modify: `scripts/make-local-cert.sh`
- Modify: `scripts/test.sh`

- [ ] **Step 1: Rewrite Makefile**

Replace the entire `Makefile` with:

```makefile
APP      = AutoMount.app
BINARY   = automount
CONFIG   = release
BUILDDIR = .build/$(CONFIG)
CONTENTS = $(APP)/Contents
PREFIX  ?= /Applications

SIGN_IDENTITY ?=
SIGN_ARG := $(if $(SIGN_IDENTITY),$(SIGN_IDENTITY),-)

.PHONY: build bundle sign app install dist dist-sha clean

build:
	swift build -c $(CONFIG)

bundle: build
	rm -rf $(APP)
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	cp $(BUILDDIR)/$(BINARY) $(CONTENTS)/MacOS/$(BINARY)
	cp Resources/Info.plist $(CONTENTS)/Info.plist

sign: bundle
	@if [ -n "$(SIGN_IDENTITY)" ]; then \
	  echo "Signing with stable identity: $(SIGN_IDENTITY)"; \
	else \
	  echo "Signing ad-hoc (cdhash changes each rebuild -> Keychain/TCC re-auth)"; \
	fi
	codesign --force --deep --sign "$(SIGN_ARG)" \
	  --options runtime --identifier com.huangyrcn.automount $(APP)

app: sign

install: sign
	rm -rf $(PREFIX)/$(APP)
	cp -R $(APP) $(PREFIX)/$(APP)

dist: sign
	rm -rf dist
	mkdir -p dist
	cd dist && zip -r -q AutoMount.zip ../$(APP)

dist-sha: dist
	@shasum -a 256 dist/AutoMount.zip

clean:
	rm -rf .build $(APP) dist
```

- [ ] **Step 2: Rewrite Info.plist**

Replace the entire `Resources/Info.plist` with:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>AutoMount</string>
  <key>CFBundleDisplayName</key><string>AutoMount</string>
  <key>CFBundleIdentifier</key><string>com.huangyrcn.automount</string>
  <key>CFBundleExecutable</key><string>automount</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSNetworkVolumesUsageDescription</key><string>AutoMount needs access to SMB network volumes so it can mount and monitor your configured NAS shares.</string>
</dict>
</plist>
```

- [ ] **Step 3: Update .gitignore**

Replace `.gitignore` with:

```
.build/
*.xcodeproj
AutoMount.app/
dist/
.DS_Store
```

- [ ] **Step 4: Update scripts/make-local-cert.sh**

Replace the entire `scripts/make-local-cert.sh` with:

```bash
#!/usr/bin/env bash
# Create a stable local self-signed Code Signing identity for AutoMount dev builds.
# Usage:  bash scripts/make-local-cert.sh
# Then:   make sign SIGN_IDENTITY="AutoMount Local Code Signing"
set -u

IDENTITY="AutoMount Local Code Signing"
P12_PASS="automount"
LOGIN_KC="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning -v 2>/dev/null | grep -qF "$IDENTITY"; then
  echo "Identity already present; nothing to do:"
  security find-identity -p codesigning -v | grep -F "$IDENTITY"
  exit 0
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT; cd "$WORK"

cat > am.cnf <<'CFG'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = AutoMount Local Code Signing
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CFG

echo "==> Generating self-signed Code Signing certificate"
openssl req -x509 -newkey rsa:2048 -keyout am.key -out am.crt \
  -days 3650 -nodes -config am.cnf

echo "==> Packaging .p12 (legacy algorithms for Apple compatibility)"
openssl pkcs12 -export -legacy -inkey am.key -in am.crt \
  -out am.p12 -name "$IDENTITY" -passout "pass:$P12_PASS" 2>/dev/null \
|| openssl pkcs12 -export -inkey am.key -in am.crt \
  -out am.p12 -name "$IDENTITY" -passout "pass:$P12_PASS"

echo "==> Importing into login keychain (authorizes codesign to use the key)"
security import am.p12 -k "$LOGIN_KC" -P "$P12_PASS" -T /usr/bin/codesign

echo "==> Trusting the cert for code signing (sudo will prompt for your password)"
sudo security add-trusted-cert -d -r trustRoot -p codeSign \
  -k /Library/Keychains/System.keychain am.crt
```

- [ ] **Step 5: Update scripts/test.sh comment**

In `scripts/test.sh`, replace:

```bash
# Run KeyMount's Swift Testing suite under CommandLineTools (no full Xcode).
```

with:

```bash
# Run AutoMount's Swift Testing suite under CommandLineTools (no full Xcode).
```

- [ ] **Step 6: Build, sign, and verify bundle**

Run: `make sign 2>&1 | tail -5`
Expected: BUILD SUCCEEDED, KeyMount.app built and signed (as AutoMount.app)

Verify: `ls -la AutoMount.app/Contents/MacOS/automount`
Expected: binary exists and is executable

- [ ] **Step 7: Commit**

```bash
git add -A && git commit -m "Update build system: Makefile, Info.plist, scripts for AutoMount"
```

---

### Task 5: Replace Homebrew formula with Cask

**Files:**
- Delete: `HomebrewFormula/keymount.rb`
- Delete: `HomebrewFormula/` directory
- Create: `HomebrewCask/automount.rb`

- [ ] **Step 1: Delete old formula**

```bash
git rm HomebrewFormula/keymount.rb && rmdir HomebrewFormula
```

- [ ] **Step 2: Create Cask file**

Create `HomebrewCask/automount.rb`:

```ruby
cask "automount" do
  version "0.1.0"
  sha256 "PLACEHOLDER"

  url "https://github.com/huangyrcn/automount/releases/download/v#{version}/AutoMount.zip"
  name "AutoMount"
  desc "Keychain-based SMB auto-mounter for macOS"
  homepage "https://github.com/huangyrcn/automount"

  depends_on macos: ">= :ventura"

  app "AutoMount.app"

  zap trash: [
    "~/Library/Application Support/AutoMount",
    "~/Library/Preferences/com.huangyrcn.automount.plist",
  ]

  caveats <<~EOS
    AutoMount is a menu-bar app. After install, launch it from
    /Applications or Spotlight, then add your NAS in Preferences.

    Because this build is unsigned, macOS will ask you to authorize
    Keychain access once on first launch (click "Always Allow").
  EOS
end
```

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "Replace Homebrew formula with Cask for automount"
```

---

### Task 6: Rewrite README

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Write new README**

Replace the entire `README.md` with:

```markdown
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
```

- [ ] **Step 2: Commit**

```bash
git add README.md && git commit -m "Rewrite README for AutoMount with Cask install path"
```

---

### Task 7: Update test files

**Files:**
- Modify: `Tests/AutoMountKitTests/ConfigStoreTests.swift`

- [ ] **Step 1: Update ConfigStoreTests path reference**

In `Tests/AutoMountKitTests/ConfigStoreTests.swift`, find and replace:

```swift
.appendingPathComponent("keymount-test-\(UUID().uuidString)")
```

with:

```swift
.appendingPathComponent("automount-test-\(UUID().uuidString)")
```

- [ ] **Step 2: Run full test suite**

Run: `swift test 2>&1 | tail -5`
Expected: all 42 tests PASS

- [ ] **Step 3: Commit**

```bash
git add -A && git commit -m "Update test references for AutoMount rename"
```

---

### Task 8: Update memory and design docs

**Files:**
- Modify: `.claude/memory/project-goal.md`
- Modify: `.claude/memory/MEMORY.md`
- Modify: `docs/superpowers/specs/2026-06-04-menu-reactivity-status-design.md`

- [ ] **Step 1: Update project goal memory**

Replace `.claude/memory/project-goal.md` with:

```markdown
---
name: project-goal
description: AutoMount 的项目定调与核心目标
metadata:
  type: project
---

基于钥匙串的 Samba 挂载工具，智能处理网络波动，best-effort 保持挂载。

**Why:** 代码能看出"做了什么"，但看不出项目方向和设计哲学。这句话锚定了三个维度——凭据安全（钥匙串）、韧性策略（智能防抖）、目标定位（best-effort 而非 guarantee）。未来做功能取舍时回看这句：符合的推进，不符合的慎重考虑。

**How to apply:** 新功能提案时对照三要素——是否增强凭据安全？是否改善网络波动下的韧性？是否符合 best-effort 哲学（不追求完美保证，追求尽力恢复+透明通知）？
```

- [ ] **Step 2: Update memory index**

Replace `.claude/memory/MEMORY.md` with:

```markdown
- [Project Goal](project-goal.md) — 项目定调：基于钥匙串的 Samba 挂载工具，智能处理网络波动，best-effort 保持挂载
```

- [ ] **Step 3: Update old design spec references**

In `docs/superpowers/specs/2026-06-04-menu-reactivity-status-design.md`, replace `KeyMount` with `AutoMount`:

```bash
sed -i '' 's/KeyMount/AutoMount/g' docs/superpowers/specs/2026-06-04-menu-reactivity-status-design.md
```

- [ ] **Step 4: Commit**

```bash
git add -A && git commit -m "Update memory and design docs: KeyMount → AutoMount"
```

---

### Task 9: Final verification — build, test, dist, grep

**Files:**
- No changes

- [ ] **Step 1: Full clean build**

```bash
swift build -c release 2>&1 | tail -5
```
Expected: BUILD SUCCEEDED

- [ ] **Step 2: Run all tests**

```bash
swift test 2>&1 | tail -5
```
Expected: all 42 tests PASS

- [ ] **Step 3: Build dist zip and verify**

```bash
make dist 2>&1 | tail -5
```
Expected: `dist/AutoMount.zip` created

Verify zip contents:

```bash
unzip -l dist/AutoMount.zip | head -10
```
Expected: contains `AutoMount.app/Contents/MacOS/automount` and `Info.plist`

- [ ] **Step 4: Verify no residual KeyMount references in user-facing artifacts**

```bash
grep -ri "KeyMount\|keymount\|com\.ray\.keymount" Sources/ Tests/ Makefile Package.swift README.md Resources/Info.plist HomebrewCask/ scripts/ .gitignore 2>/dev/null
```
Expected: no matches

- [ ] **Step 5: Verify dist-sha works**

```bash
make dist-sha
```
Expected: outputs a sha256 hash

- [ ] **Step 6: Commit if any fixups needed**

Only commit if grep found residual references and you fixed them.
