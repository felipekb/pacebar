SHELL := /bin/zsh
APP := .build/PaceBar.app
DEST := $(HOME)/Applications/PaceBar.app
CORE := Sources/Usage.swift Sources/Providers.swift Sources/CLI.swift
SOURCES := $(wildcard Sources/*.swift)
RESOURCES := Resources/codex.png Resources/claude.png Resources/Icons-LICENSE.txt
SWIFT := xcrun swiftc -swift-version 6 -warnings-as-errors -target $(shell uname -m)-apple-macos14.0

.PHONY: build test check install run previews lint
build: $(APP)/Contents/MacOS/PaceBar

.build:
	mkdir -p $@

.build/PaceBar.icns: Tools/AppIcon.swift | .build
	xcrun swift $< .build/PaceBar.iconset
	iconutil -c icns .build/PaceBar.iconset -o $@

$(APP)/Contents/MacOS/PaceBar: $(SOURCES) $(RESOURCES) Resources/Info.plist .build/PaceBar.icns Makefile
	mkdir -p $(APP)/Contents/{MacOS,Resources}
	cp Resources/Info.plist $(APP)/Contents/
	cp $(RESOURCES) .build/PaceBar.icns $(APP)/Contents/Resources/
	$(SWIFT) -O -parse-as-library $(SOURCES) -o $@
	codesign --force --sign - --identifier local.pacebar.PaceBar $(APP)
	codesign --verify --strict $(APP)

.build/CoreTests: $(CORE) Tests/CoreTests.swift Makefile | .build
	$(SWIFT) -parse-as-library $(CORE) Tests/CoreTests.swift -o $@

test: .build/CoreTests
	.build/CoreTests

check: .build/CoreTests
	.build/CoreTests --live

.build/PreviewTests: $(filter-out Sources/PaceBar.swift,$(SOURCES)) Tests/PreviewTests.swift $(RESOURCES) Makefile | .build
	cp Resources/*.png .build/
	$(SWIFT) -parse-as-library $(filter %.swift,$^) -o $@

previews: .build/PreviewTests
	.build/PreviewTests

lint:
	xcrun swift-format lint --strict --recursive Sources Tests Tools

install: build
	mkdir -p "$(HOME)/Applications"
	ditto "$(APP)" "$(DEST)"
	codesign --verify --strict "$(DEST)"

run: install
	open -g "$(DEST)"
