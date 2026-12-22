APP_NAME := Pomo
BUILD_DIR := build
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS_DIR := $(APP_BUNDLE)/Contents
MACOS_DIR := $(CONTENTS_DIR)/MacOS
RESOURCES_DIR := $(CONTENTS_DIR)/Resources
INSTALL_PATH := /Applications/$(APP_NAME).app

.PHONY: test build install clean

test:
	swift test

build:
	@set -eu; \
	swift build -c release; \
	BIN_DIR="$$(swift build -c release --show-bin-path)"; \
	rm -rf "$(APP_BUNDLE)"; \
	mkdir -p "$(MACOS_DIR)" "$(RESOURCES_DIR)"; \
	cp "$$BIN_DIR/$(APP_NAME)" "$(MACOS_DIR)/$(APP_NAME)"; \
	cp Packaging/Info.plist "$(CONTENTS_DIR)/Info.plist"; \
	swift Packaging/generate_icon.swift "$(RESOURCES_DIR)/AppIcon.icns"; \
	codesign --force --deep --sign - "$(APP_BUNDLE)"; \
	codesign --verify --deep --strict "$(APP_BUNDLE)"; \
	echo "Built $(APP_BUNDLE)"

install: build
	rm -rf "$(INSTALL_PATH)"
	ditto "$(APP_BUNDLE)" "$(INSTALL_PATH)"
	@echo "Installed $(INSTALL_PATH)"

clean:
	swift package clean
	rm -rf "$(BUILD_DIR)"
