APP_NAME      = DreamBar
BUNDLE_ID     = com.s0yora.dreambar
VERSION       = 0.0.0
BUILD_DIR     = .build/release
RELEASE_DIR   = release
APP_BUNDLE    = $(RELEASE_DIR)/$(APP_NAME).app
DMG_NAME      = $(RELEASE_DIR)/$(APP_NAME)-$(VERSION).dmg
DMG_STAGING   = /tmp/$(APP_NAME)-dmg

.PHONY: all build app dmg clean

all: app

# Step 1: compile
build:
	swift build -c release --disable-sandbox

# Step 2: assemble .app bundle
app: build
	@echo "→ Assembling $(APP_BUNDLE)..."
	@mkdir -p $(RELEASE_DIR)
	@rm -rf $(APP_BUNDLE)
	@mkdir -p $(APP_BUNDLE)/Contents/MacOS
	@mkdir -p $(APP_BUNDLE)/Contents/Resources

	@# Binary
	cp $(BUILD_DIR)/$(APP_NAME) $(APP_BUNDLE)/Contents/MacOS/

	@# Info.plist
	cp Sources/DreamBar/Info.plist $(APP_BUNDLE)/Contents/

	@# App icon
	cp Sources/DreamBar/Resources/AppIcon.icns $(APP_BUNDLE)/Contents/Resources/

	@# SPM resource bundle
	@[ -d "$(BUILD_DIR)/DreamBar_DreamBar.bundle" ] || \
		(echo "ERROR: DreamBar_DreamBar.bundle not found in $(BUILD_DIR)" && exit 1)
	@cp -r $(BUILD_DIR)/DreamBar_DreamBar.bundle $(APP_BUNDLE)/Contents/Resources/

	@# Copy InfoPlist.strings to app's root Resources so macOS can find them
	@for lproj in Sources/DreamBar/Resources/*.lproj; do \
		lang=$$(basename $$lproj); \
		mkdir -p $(APP_BUNDLE)/Contents/Resources/$$lang; \
		if [ -f "$$lproj/InfoPlist.strings" ]; then \
			cp "$$lproj/InfoPlist.strings" $(APP_BUNDLE)/Contents/Resources/$$lang/; \
		fi; \
	done

	@# Ad-hoc code signature (no Apple Developer account required)
	codesign --force --deep --sign - \
		--entitlements Sources/DreamBar/DreamBar.entitlements \
		$(APP_BUNDLE)

	@echo "✓ $(APP_BUNDLE) ready"

# Step 3: create .dmg
dmg: app
	@echo "→ Creating $(DMG_NAME)..."
	@rm -rf "$(DMG_STAGING)"
	@mkdir -p "$(DMG_STAGING)"
	@cp -r $(APP_BUNDLE) "$(DMG_STAGING)/"
	@ln -s /Applications "$(DMG_STAGING)/Applications"

	@rm -f $(DMG_NAME)
	hdiutil create \
		-volname "$(APP_NAME)" \
		-srcfolder "$(DMG_STAGING)" \
		-ov \
		-format UDZO \
		"$(DMG_NAME)"

	@rm -rf "$(DMG_STAGING)"
	@echo "✓ $(DMG_NAME) ready"

# Cleanup
clean:
	@rm -rf $(APP_BUNDLE) $(DMG_NAME)
	swift package clean
