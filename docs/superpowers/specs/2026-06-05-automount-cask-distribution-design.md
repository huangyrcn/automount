# AutoMount Cask Distribution & Full Rename

Date: 2026-06-05

## Goal

Stage-1 internal-test distribution: rename the product from KeyMount to AutoMount, ship unsigned `AutoMount.zip` via GitHub Releases, and distribute through a Homebrew Cask in a dedicated tap. No Apple Developer account, no notarization, no migration from KeyMount.

## Section 1: Full Rename — KeyMount → AutoMount

Every user-facing and internal identifier is renamed. No migration from old KeyMount data.

| Item | Before | After |
|---|---|---|
| App bundle | `KeyMount.app` | `AutoMount.app` |
| Executable | `keymount` | `automount` |
| Swift package name | `KeyMount` | `AutoMount` |
| Library target | `KeyMountKit` | `AutoMountKit` |
| Executable target | `keymount` | `automount` |
| Test target | `KeyMountKitTests` | `AutoMountKitTests` |
| Source dirs | `Sources/KeyMountKit`, `Sources/keymount` | `Sources/AutoMountKit`, `Sources/automount` |
| Test dir | `Tests/KeyMountKitTests` | `Tests/AutoMountKitTests` |
| Swift imports | `import KeyMountKit` | `import AutoMountKit` |
| App struct | `KeyMountApp` | `AutoMountApp` |
| Version namespace | `KeyMount.version` | `AutoMount.version` |
| Bundle ID | `com.ray.keymount` | `com.huangyrcn.automount` |
| Config dir | `Application Support/KeyMount` | `Application Support/AutoMount` |
| Keychain service | `KeyMount` | `AutoMount` |
| Notification title | `KeyMount` | `AutoMount` |
| NSLog prefix | `KeyMount:` | `AutoMount:` |
| README / docs / cask | KeyMount references | AutoMount references |
| Release zip | `KeyMount.zip` | `AutoMount.zip` |
| Cask token | `keymount` | `automount` |
| Local signing cert CN | `KeyMount Local Code Signing` | `AutoMount Local Code Signing` |

**No migration:** AutoMount does not read old `~/Library/Application Support/KeyMount/config.json`, does not read old Keychain items with service `KeyMount`, does not migrate old SMAppService login items, does not delete old `/Applications/KeyMount.app`. Users reconfigure from scratch.

**Risk control:** Implementation order is: (1) `git mv` directories, (2) update `Package.swift`, (3) global find-replace in source/docs, (4) `swift test`, (5) `make dist`, (6) grep for residual `KeyMount` in user-facing artifacts.

## Section 2: Distribution Pipeline

### GitHub Release flow (manual)

```
make dist                          # produces dist/AutoMount.zip
make dist-sha                      # prints sha256 for cask update
# edit HomebrewCask/automount.rb with the new sha256
gh release create v0.1.0 dist/AutoMount.zip --title "AutoMount 0.1.0"
# push updated automount.rb to huangyrcn/homebrew-tap
```

### `make dist`

Depends on `sign`. Creates `dist/AutoMount.zip` containing `AutoMount.app`.

### `make dist-sha`

Depends on `dist`. Outputs `sha256` of the zip for pasting into the cask file.

### Two-repository structure

```
huangyrcn/automount           # app source, README, GitHub Releases, issues
huangyrcn/homebrew-tap        # Homebrew tap
  └── Casks
      └── automount.rb
```

User install command:

```
brew install --cask huangyrcn/tap/automount
```

Homebrew tap shorthand: `huangyrcn/tap` → GitHub repo `huangyrcn/homebrew-tap`.

### Cask file: `HomebrewCask/automount.rb`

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

`sha256` is `PLACEHOLDER` in the repo; updated with the real value each release (from `make dist-sha`), then pushed to the tap repo.

### Uninstall

```
brew uninstall --cask huangyrcn/tap/automount
```

Cask `zap` cleans config dir and prefs plist. Keychain items must be removed manually (standard Homebrew Cask convention).

## Section 3: Build System Updates

### Makefile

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

### Info.plist

```xml
<key>CFBundleName</key><string>AutoMount</string>
<key>CFBundleDisplayName</key><string>AutoMount</string>
<key>CFBundleIdentifier</key><string>com.huangyrcn.automount</string>
<key>CFBundleExecutable</key><string>automount</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSNetworkVolumesUsageDescription</key><string>AutoMount needs access to SMB network volumes so it can mount and monitor your configured NAS shares.</string>
```

### .gitignore

```
.build/
*.xcodeproj
AutoMount.app/
dist/
.DS_Store
```

### Files to delete

| File | Reason |
|---|---|
| `HomebrewFormula/keymount.rb` | Replaced by `HomebrewCask/automount.rb` |
| `HomebrewFormula/` directory | Empty after deletion |

### Files to add

| File | Purpose |
|---|---|
| `HomebrewCask/automount.rb` | Cask definition (sha256 placeholder) |

### Files to modify

| File | Change |
|---|---|
| `scripts/make-local-cert.sh` | CN → `AutoMount Local Code Signing`, references updated |
| All source files under `Sources/` | `KeyMountKit` → `AutoMountKit`, `KeyMountApp` → `AutoMountApp`, `KeyMount.version` → `AutoMount.version`, `KeyMount` strings → `AutoMount`, `com.ray.keymount` → `com.huangyrcn.automount`, `keymount` → `automount` |
| All test files under `Tests/` | Same replacements + `@testable import AutoMountKit` |
| `Package.swift` | Package name, target names, paths |
| `README.md` | Full rewrite (Section 4) |
| `docs/superpowers/specs/2026-06-04-menu-reactivity-status-design.md` | KeyMount → AutoMount references |

## Section 4: README Rewrite

Structure:

```
# AutoMount

One-liner: 基于钥匙串的 SMB 挂载工具，智能处理网络波动，best-effort 保持挂载。

## Requirements
- macOS 13 (Ventura) or later

## Install (Homebrew Cask)
brew tap huangyrcn/tap
brew install --cask huangyrcn/tap/automount

Then: open Preferences, add NAS, add shares, toggle Open at Login.

Unsigned build caveat: one Keychain "Always Allow" on first launch.

## Build from a clone
make sign / make install / stable local signing section

## Release
make dist / make dist-sha / gh release create

## How it works
(Same content, KeyMount → AutoMount)

## Manual test checklist
(Same content, KeyMount → AutoMount)

## Known permissions note
(Same content, KeyMount → AutoMount)

## Scope (v1)
(Same content, KeyMount → AutoMount)
```

Key changes from current README:
- Install path switches from `brew install keymount` (formula) to `brew install --cask huangyrcn/tap/automount`
- Removes Homebrew formula caveats (cask has its own)
- All `KeyMount` text → `AutoMount`
- Adds "Release" section (`make dist` / `make dist-sha` / `gh release create`)
- Retains "Stable local signing" section (still useful for dev)

## Out of Scope

- GitHub Actions automated releases (stage 2)
- Apple Developer ID signing / notarization (stage 2)
- KeyMount → AutoMount data migration
- Sparkle auto-update framework
- DMG packaging
