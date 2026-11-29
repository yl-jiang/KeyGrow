DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR

APP_DIR := dist/KeyGrow.app
APP_CONTENTS := $(APP_DIR)/Contents

.PHONY: build run app clean

build:
	swift build

run:
	swift run KeyGrow

app:
	swift build -c release --product KeyGrow
	mkdir -p "$(APP_CONTENTS)/MacOS" "$(APP_CONTENTS)/Resources"
	cp ".build/release/KeyGrow" "$(APP_CONTENTS)/MacOS/KeyGrow"
	cp "Resources/Info.plist" "$(APP_CONTENTS)/Info.plist"
	cp "Resources/AppIcon.icns" "$(APP_CONTENTS)/Resources/AppIcon.icns"
	test -d ".build/release/KeyGrow_KeyGrow.bundle"
	cp -R ".build/release/KeyGrow_KeyGrow.bundle" "$(APP_CONTENTS)/Resources/"
	plutil -lint "$(APP_CONTENTS)/Info.plist"
	codesign --force --sign - "$(APP_DIR)"

clean:
	swift package clean
	rm -rf dist
