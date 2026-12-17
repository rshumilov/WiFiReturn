APP = .build/WiFiReturn.app
CONTENTS = $(APP)/Contents
BIN = $(CONTENTS)/MacOS
AGENTS = $(CONTENTS)/Library/LaunchAgents
SIGN ?= -
SWIFTC = xcrun swiftc -swift-version 5 -O -target arm64-apple-macos14 -module-cache-path .build/cache
VERSION = $(shell plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
ARCHIVE = WiFiReturn-$(VERSION)-arm64.zip

.PHONY: build test release
build:
	@mkdir -p "$(BIN)" "$(AGENTS)" "$(CONTENTS)/Resources" .build/WiFiReturn.iconset
	cp Resources/Info.plist "$(CONTENTS)/Info.plist"
	cp Resources/io.github.rshumilov.WiFiReturn.watch.plist "$(AGENTS)/"
	$(SWIFTC) Sources/Network.swift Sources/Panel.swift Sources/WiFiReturn.swift -o "$(BIN)/WiFiReturn"
	$(SWIFTC) Sources/Watch.swift -o "$(BIN)/WiFiReturnWatch"
	$(SWIFTC) Tools/Icon.swift -o .build/icon
	.build/icon .build/WiFiReturn.iconset
	iconutil -c icns .build/WiFiReturn.iconset -o "$(CONTENTS)/Resources/WiFiReturn.icns"
	codesign --force --timestamp=none --sign "$(SIGN)" "$(BIN)/WiFiReturnWatch"
	codesign --force --timestamp=none --sign "$(SIGN)" "$(APP)"
	codesign --verify --deep --strict "$(APP)"

test:
	@mkdir -p .build
	$(SWIFTC) Sources/Network.swift Tests/Tests.swift -o .build/checks
	.build/checks

release: test build
	@mkdir -p dist
	ditto -c -k --keepParent --norsrc --noextattr --noacl "$(APP)" "dist/$(ARCHIVE)"
	cd dist && shasum -a 256 "$(ARCHIVE)" > SHA256SUMS
