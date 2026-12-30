SHELL := /bin/zsh
APP := .build/PaceBar.app
DEST := $(HOME)/Applications/PaceBar.app
EXTENSION := $(APP)/Contents/PlugIns/PaceBarWidgets.appex
SIGN_IDENTITY ?= -
SHARED := Sources/Usage.swift Sources/WidgetSnapshot.swift
CORE := $(SHARED) Sources/Providers.swift Sources/CLI.swift
SOURCES := $(wildcard Sources/*.swift) Widgets/WidgetFace.swift
WIDGET := $(SHARED) Sources/Meters.swift $(wildcard Widgets/*.swift)
RESOURCES := Resources/codex.png Resources/claude.png Resources/Icons-LICENSE.txt
SWIFT := xcrun swiftc -swift-version 6 -warnings-as-errors -target $(shell uname -m)-apple-macos14.0

.PHONY: build test check install run previews lint
build: $(APP)/Contents/MacOS/PaceBar

.build:
	mkdir -p $@

.build/PaceBar.icns: Tools/AppIcon.swift | .build
	xcrun swift $< .build/PaceBar.iconset
	iconutil -c icns .build/PaceBar.iconset -o $@

$(EXTENSION)/Contents/MacOS/PaceBarWidgets: $(WIDGET) Widgets/Info.plist Widgets/PaceBarWidgets.entitlements $(RESOURCES) Makefile | .build
	mkdir -p $(EXTENSION)/Contents/{MacOS,Resources}
	cp Widgets/Info.plist $(EXTENSION)/Contents/
	cp $(RESOURCES) $(EXTENSION)/Contents/Resources/
	$(SWIFT) -O -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain $(WIDGET) -o $@
	codesign --force --sign "$(SIGN_IDENTITY)" --entitlements Widgets/PaceBarWidgets.entitlements $(EXTENSION)
	codesign --verify --strict $(EXTENSION)

$(APP)/Contents/MacOS/PaceBar: $(SOURCES) $(RESOURCES) Resources/Info.plist .build/PaceBar.icns $(EXTENSION)/Contents/MacOS/PaceBarWidgets Makefile
	mkdir -p $(APP)/Contents/{MacOS,Resources}
	cp Resources/Info.plist $(APP)/Contents/
	cp $(RESOURCES) .build/PaceBar.icns $(APP)/Contents/Resources/
	$(SWIFT) -O -parse-as-library $(SOURCES) -o $@
	codesign --force --sign "$(SIGN_IDENTITY)" --identifier local.pacebar.PaceBar $(APP)
	codesign --verify --deep --strict $(APP)

.build/CoreTests: $(CORE) Tests/CoreTests.swift Makefile | .build
	$(SWIFT) -parse-as-library $(CORE) Tests/CoreTests.swift -o $@

test: .build/CoreTests
	.build/CoreTests

check: .build/CoreTests
	.build/CoreTests --live

.build/PreviewTests: $(filter-out Sources/PaceBar.swift,$(SOURCES)) Widgets/UsageTimeline.swift Tests/PreviewTests.swift $(RESOURCES) Makefile | .build
	cp Resources/*.png .build/
	$(SWIFT) -parse-as-library $(filter %.swift,$^) -o $@

previews: .build/PreviewTests
	.build/PreviewTests

lint:
	xcrun swift-format lint --strict --recursive Sources Widgets Tests Tools

install: build
	mkdir -p "$(HOME)/Applications"
	ditto "$(APP)" "$(DEST)"
	codesign --verify --deep --strict "$(DEST)"

run: install
	open -g "$(DEST)"
