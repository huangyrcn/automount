APP      = KeyMount.app
BINARY   = keymount
CONFIG   = release
BUILDDIR = .build/$(CONFIG)
CONTENTS = $(APP)/Contents
PREFIX  ?= /Applications

.PHONY: build bundle sign install clean

build:
	swift build -c $(CONFIG)

bundle: build
	rm -rf $(APP)
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	cp $(BUILDDIR)/$(BINARY) $(CONTENTS)/MacOS/$(BINARY)
	cp Resources/Info.plist $(CONTENTS)/Info.plist

sign: bundle
	codesign --force --deep --sign - \
	  --options runtime --identifier com.ray.keymount $(APP)

install: sign
	rm -rf $(PREFIX)/$(APP)
	cp -R $(APP) $(PREFIX)/$(APP)

clean:
	rm -rf .build $(APP)
