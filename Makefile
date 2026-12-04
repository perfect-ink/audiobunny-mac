APP_NAME       := AudioBunny

# Builds go in build/ at the repo root (docs/rules/native.md), not SwiftPM's
# default .build/. Every swift build/test call passes --scratch-path.
BUILD_DIR      := build
SWIFT_BUILD    := swift build --scratch-path $(BUILD_DIR)
SWIFT_TEST     := swift test --scratch-path $(BUILD_DIR)

DEBUG_BIN      := $(BUILD_DIR)/debug/$(APP_NAME)
RELEASE_BIN    := $(BUILD_DIR)/release/$(APP_NAME)
DEBUG_BUNDLE   := $(BUILD_DIR)/debug/$(APP_NAME).app
RELEASE_BUNDLE := $(BUILD_DIR)/release/$(APP_NAME).app
INSTALL_PATH   := /Applications/$(APP_NAME).app

# VST2Prober is built universal (arm64 + x86_64) so it can dlopen Intel-only
# VST2 plugins under Rosetta as well as native arm64 ones — see PluginManager's
# VST2 category probing.
# Ask SwiftPM for the output directory; it varies by build system/toolchain.
VST2PROBER_DEBUG   = $$($(SWIFT_BUILD) -c debug --arch arm64 --arch x86_64 --product VST2Prober --show-bin-path)/VST2Prober
VST2PROBER_RELEASE = $$($(SWIFT_BUILD) -c release --arch arm64 --arch x86_64 --product VST2Prober --show-bin-path)/VST2Prober

.PHONY: all setup dev build clean open close install install-open uninstall reinstall \
        test test-stress package publish help rules rules-check
.DEFAULT_GOAL := all

# Release packaging. The version comes from Info.plist; the zip keeps a fixed
# name so audio-bunny.com can link to releases/latest/download/AudioBunny.zip.
VERSION        = $$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
RELEASE_ZIP    := $(BUILD_DIR)/release/$(APP_NAME).zip
RELEASE_REPO   := perfect-ink/audiobunny-mac
# Ad-hoc signed until a Developer ID certificate is set up; pass
# SIGN_IDENTITY="Developer ID Application: …" to sign for distribution.
SIGN_IDENTITY  ?= -

# ── Default ───────────────────────────────────────────────────────────────────

all: setup dev

# ── Setup ─────────────────────────────────────────────────────────────────────

setup:
	@command -v swift >/dev/null || { echo "✗ Swift not found. Install Xcode or the Command Line Tools (xcode-select --install)."; exit 1; }
	@git config core.hooksPath githooks
	@echo "▸ Swift is installed; pre-commit hook (make test) enabled"

# ── Development ───────────────────────────────────────────────────────────────

dev:
	@echo "▸ Killing any running $(APP_NAME)…"
	-killall "$(APP_NAME)" 2>/dev/null
	@rm -rf $(DEBUG_BUNDLE)
	@echo "▸ Building $(APP_NAME) (debug)…"
	$(SWIFT_BUILD) -c debug
	@echo "▸ Building VST2Prober (universal)…"
	$(SWIFT_BUILD) -c debug --arch arm64 --arch x86_64 --product VST2Prober
	@mkdir -p $(DEBUG_BUNDLE)/Contents/MacOS $(DEBUG_BUNDLE)/Contents/Resources
	@cp $(DEBUG_BIN) $(DEBUG_BUNDLE)/Contents/MacOS/$(APP_NAME)
	@cp $(VST2PROBER_DEBUG) $(DEBUG_BUNDLE)/Contents/MacOS/VST2Prober
	@cp Info.plist $(DEBUG_BUNDLE)/Contents/Info.plist
	@cp AppIcon.icns $(DEBUG_BUNDLE)/Contents/Resources/AppIcon.icns
	@cp -R $(BUILD_DIR)/debug/$(APP_NAME)_$(APP_NAME).bundle $(DEBUG_BUNDLE)/Contents/Resources/
	open $(DEBUG_BUNDLE)

# ── Production ────────────────────────────────────────────────────────────────

build:
	@echo "▸ Building $(APP_NAME) (release)…"
	$(SWIFT_BUILD) -c release
	@echo "▸ Building VST2Prober (universal)…"
	$(SWIFT_BUILD) -c release --arch arm64 --arch x86_64 --product VST2Prober
	@mkdir -p $(RELEASE_BUNDLE)/Contents/MacOS $(RELEASE_BUNDLE)/Contents/Resources
	@cp $(RELEASE_BIN) $(RELEASE_BUNDLE)/Contents/MacOS/$(APP_NAME)
	@cp $(VST2PROBER_RELEASE) $(RELEASE_BUNDLE)/Contents/MacOS/VST2Prober
	@cp Info.plist $(RELEASE_BUNDLE)/Contents/Info.plist
	@cp AppIcon.icns $(RELEASE_BUNDLE)/Contents/Resources/AppIcon.icns
	@cp -R $(BUILD_DIR)/release/$(APP_NAME)_$(APP_NAME).bundle $(RELEASE_BUNDLE)/Contents/Resources/

package: build
	@echo "▸ Signing ($(SIGN_IDENTITY))…"
	# No --entitlements: AudioBunny.entitlements includes Sign in with Apple,
	# which needs a provisioning profile, and macOS refuses to launch an
	# ad-hoc signed app that claims it (same as make build/install today).
	codesign --force --deep --sign "$(SIGN_IDENTITY)" $(RELEASE_BUNDLE)
	codesign --verify --deep --strict $(RELEASE_BUNDLE)
	ditto -c -k --sequesterRsrc --keepParent $(RELEASE_BUNDLE) $(RELEASE_ZIP)
	@echo "▸ Packaged $(RELEASE_ZIP) (v$(VERSION))"

# Tags v<version> on the current commit and uploads the zip as a GitHub release.
publish: package
	gh release create "v$(VERSION)" $(RELEASE_ZIP) --repo $(RELEASE_REPO) \
		--target $$(git rev-parse HEAD) --title "AudioBunny $(VERSION)" --generate-notes

open:
	@test -d $(DEBUG_BUNDLE) || { echo "✗ No dev build yet. Run make dev."; exit 1; }
	open $(DEBUG_BUNDLE)

close:
	-killall "$(APP_NAME)" 2>/dev/null

# ── Install ───────────────────────────────────────────────────────────────────

install: build
	@cp -R $(RELEASE_BUNDLE) $(INSTALL_PATH)
	@echo "▸ Installed to $(INSTALL_PATH)"

install-open: close install
	open $(INSTALL_PATH)

uninstall: close
	@rm -rf $(INSTALL_PATH)
	@echo "▸ Uninstalled $(APP_NAME)"

reinstall: uninstall install

# ── Testing ───────────────────────────────────────────────────────────────────
# make test is the default pre-commit/pre-request check: build + unit tests
# only (seconds). The launch stress test is slow (relaunches the app 8x) and
# is for specifically tracking down startup/scanning crashes — run it
# explicitly via `make test-stress`, not as part of routine testing.

test:
	@echo "▸ Building $(APP_NAME) (debug)…"
	$(SWIFT_BUILD) -c debug
	@echo "▸ Running unit tests…"
	$(SWIFT_TEST)

test-stress: test
	@echo "▸ Running launch stress test…"
	scripts/stress_test.sh

# ── Cleanup ───────────────────────────────────────────────────────────────────

clean:
	@rm -rf $(BUILD_DIR) .build
	@echo "▸ Cleaned build artifacts"

# ── Help ──────────────────────────────────────────────────────────────────────

help:
	@echo ""
	@echo "  Setup"
	@echo "    make              setup + dev  (= make all)"
	@echo "    make setup        Check for Swift, enable the pre-commit hook"
	@echo ""
	@echo "  Development"
	@echo "    make dev          Close app, build debug, delete old bundle, open app"
	@echo "    make open         Open the dev build"
	@echo "    make close        Kill the running app"
	@echo ""
	@echo "  Production"
	@echo "    make build        Build release bundle"
	@echo "    make package      Build release, sign, zip to build/release/AudioBunny.zip"
	@echo "    make publish      package + GitHub release v<Info.plist version>"
	@echo ""
	@echo "  Install"
	@echo "    make install      Build release + copy to /Applications"
	@echo "    make install-open Close app, install, open the installed app"
	@echo "    make uninstall    Kill app + remove from /Applications"
	@echo "    make reinstall    uninstall + install"
	@echo ""
	@echo "  Testing"
	@echo "    make test         Build + unit tests (used by the pre-commit hook)"
	@echo "    make test-stress  test + launch stress test (slow; run explicitly)"
	@echo ""
	@echo "  Cleanup"
	@echo "    make clean        Remove build/ (and any old .build/)"
	@echo ""
	@echo "  Agent rules"
	@echo "    make rules        Sync shared agent rules into docs/rules/"
	@echo "    make rules-check  Show what make rules would change"
	@echo ""
	@echo "  Web app moved to ~/Sites/audiobunny-web — see that repo's Makefile."

##@ Agent rules

AGENT_RULES ?= $(HOME)/Sites/agent-rules

rules: ## Sync shared agent rules from agent-rules into docs/rules/
	@$(AGENT_RULES)/bin/agent-rules sync "$(CURDIR)"

rules-check: ## Show what `make rules` would change (exit 1 if anything)
	@$(AGENT_RULES)/bin/agent-rules check "$(CURDIR)"
