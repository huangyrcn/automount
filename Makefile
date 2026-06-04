APP      = KeyMount.app
BINARY   = keymount
CONFIG   = release
BUILDDIR = .build/$(CONFIG)
CONTENTS = $(APP)/Contents
PREFIX  ?= /Applications

# Code-signing identity. Leave empty for ad-hoc signing (the "-" pseudo-identity),
# which is fine but changes the binary's cdhash on every rebuild, forcing macOS
# to re-authorize Keychain/TCC/Full Disk Access each time. Set SIGN_IDENTITY to a
# stable local self-signed identity to keep a consistent cdhash across rebuilds:
#   make sign SIGN_IDENTITY="KeyMount Local Code Signing"
# See README "Stable local signing" for how to create that certificate.
SIGN_IDENTITY ?=
SIGN_ARG := $(if $(SIGN_IDENTITY),$(SIGN_IDENTITY),-)

.PHONY: build bundle sign app install clean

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
	  echo "Signing ad-hoc (no SIGN_IDENTITY; cdhash changes each rebuild -> Keychain/TCC/FDA re-auth)"; \
	fi
	codesign --force --deep --sign "$(SIGN_ARG)" \
	  --options runtime --identifier com.ray.keymount $(APP)

# Alias: `make app` is equivalent to `make sign`.
app: sign

install: sign
	rm -rf $(PREFIX)/$(APP)
	cp -R $(APP) $(PREFIX)/$(APP)

clean:
	rm -rf .build $(APP)
