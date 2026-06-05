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
