# Builds this fork of Zigzag and installs it on this Mac. `make help` lists the targets.
# Personal settings live in local.mk (see local.mk.example); identity and signing in Config/Fork.xcconfig.

SHELL := /bin/bash
.DEFAULT_GOAL := help

PROJECT = Zigzag.xcodeproj
SCHEME = Zigzag
# The .noindex suffix keeps Spotlight from offering the build products; build/ is git-ignored.
# scripts/test.sh has a folder of its own, build/dd.
BUILD_DIR = build/fork.noindex
RELEASE_APP = $(BUILD_DIR)/Build/Products/Release/Zigzag.app
DEBUG_APP = $(BUILD_DIR)/Build/Products/Debug/Zigzag.app
LSREGISTER = /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Use the full Xcode even though xcode-select points at the Command Line Tools.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

TEAM =
BUNDLE_ID = com.example.zigzag
INSTALL_PATH = /Applications
-include local.mk

INSTALLED_APP = $(INSTALL_PATH)/Zigzag.app
DATA_DIR = $(HOME)/Library/Application Support/Zigzag
UPSTREAM_BUNDLE_ID = wang.zigao.zigzag

# Read over every target's own settings, by scripts/test.sh's xcodebuild too.
LOCAL_XCCONFIG = Config/Local.xcconfig
export XCODE_XCCONFIG_FILE = $(CURDIR)/Config/Fork.xcconfig
XCODEBUILD = xcodebuild -quiet -project $(PROJECT) -scheme $(SCHEME) -derivedDataPath $(BUILD_DIR) \
	-destination 'platform=macOS,arch=$(shell uname -m)' -allowProvisioningUpdates

# Suites for `make test`, arguments for `make debug`, REPLACE=1 for `make install`.
ONLY ?=
ARGS ?=
REPLACE ?=

##@ Build and install

build: $(LOCAL_XCCONFIG) ## Build the Release app
	$(XCODEBUILD) -configuration Release build
	@$(call check_app,$(RELEASE_APP))

# A running copy is asked to quit, never killed: pages with unsaved changes may ask first.
install: build ## Build the Release app and install it in INSTALL_PATH (reopens it if it was running)
	@set -e; app='$(INSTALLED_APP)'; running=; \
	if [ -d "$$app" ] && ! codesign -dv "$$app" 2>&1 | grep -qx 'TeamIdentifier=$(TEAM)'; then \
		if [ "$(REPLACE)" != 1 ]; then \
			echo "ERROR: $$app is not a build of this fork. CLAUDE.md (\"How the fork's app differs\") says"; \
			echo "what carries over. To move it to the Trash and install the fork: make install REPLACE=1"; exit 1; \
		fi; \
	fi; \
	if pgrep -f "^$$app/Contents/MacOS/Zigzag" >/dev/null; then \
		running=1; id=$$(plutil -extract CFBundleIdentifier raw "$$app/Contents/Info.plist"); \
		echo "Asking Zigzag to quit"; osascript -e "tell application id \"$$id\" to quit" >/dev/null 2>&1 || true; \
		for i in {1..30}; do pgrep -f "^$$app/Contents/MacOS/Zigzag" >/dev/null || break; sleep 1; done; \
		if pgrep -f "^$$app/Contents/MacOS/Zigzag" >/dev/null; then \
			echo "ERROR: Zigzag is still running; quit it and run make install again"; exit 1; fi; \
	fi; \
	if [ -d "$$app" ] && ! codesign -dv "$$app" 2>&1 | grep -qx 'TeamIdentifier=$(TEAM)'; then \
		if [ -d "$(DATA_DIR)" ]; then \
			backup="$(DATA_DIR) (before fork $$(date +%Y-%m-%d-%H%M%S))"; ditto "$(DATA_DIR)" "$$backup"; echo "Copied the data to $$backup"; \
		fi; \
		trash "$$app"; echo "Moved the official app to the Trash"; \
	fi; \
	rm -rf "$$app"; ditto "$(RELEASE_APP)" "$$app"; \
	$(LSREGISTER) -u "$(CURDIR)/$(RELEASE_APP)" 2>/dev/null || true; $(LSREGISTER) -f "$$app"; \
	echo "Installed $$app ($$(git describe --always --dirty --exclude '*'))"; \
	if [ -n "$$running" ]; then open "$$app"; fi

run: ## Open the installed app
	open "$(INSTALLED_APP)"

check: ## Check the installed app's identity, signature, and that it won't update itself
	@$(call check_app,$(INSTALLED_APP))

uninstall: ## Remove the installed app; its data stays
	@app='$(INSTALLED_APP)'; $(call check_app,$(INSTALLED_APP)) && \
	if pgrep -f "^$$app/Contents/MacOS/Zigzag" >/dev/null; then echo "ERROR: quit Zigzag first"; exit 1; fi && \
	{ $(LSREGISTER) -u "$$app" 2>/dev/null || true; } && rm -rf "$$app" && echo "Removed $$app"

##@ Develop

debug: $(LOCAL_XCCONFIG) ## Build and launch the Debug app, "Zigzag Dev", which has its own data (ARGS="..." for arguments)
	$(XCODEBUILD) -configuration Debug build
	@if pgrep -f "^$(CURDIR)/$(DEBUG_APP)/Contents/MacOS/Zigzag" >/dev/null; then \
		echo "ERROR: Zigzag Dev is running the last build; quit it and run make debug again"; exit 1; fi
	open "$(DEBUG_APP)" $(if $(ARGS),--args $(ARGS))

test: $(LOCAL_XCCONFIG) ## Run the tests; ONLY="Suite ..." for some suites
	scripts/test.sh $(foreach suite,$(ONLY),--only $(suite))

project: ## Regenerate Zigzag.xcodeproj from project.yml (after adding, removing, or renaming files)
	@command -v xcodegen >/dev/null || { echo "ERROR: xcodegen is missing: brew install xcodegen"; exit 1; }
	xcodegen generate

logs: ## Stream the log of the installed and the Debug app
	log stream --style compact --level info --predicate 'subsystem == "$(UPSTREAM_BUNDLE_ID)" OR subsystem BEGINSWITH "$(BUNDLE_ID)"'

clean: ## Remove the build products (the tests' too)
	rm -rf $(BUILD_DIR) build/dd build/test-logs

##@ Upstream

# `main` only ever mirrors upstream: the fetch refuses anything but a fast-forward.
upstream: ## Update main from upstream; show what's new, and which files both sides changed
	git fetch origin main:main
	@base=$$(git merge-base HEAD main); \
	echo "$$(git rev-list --count HEAD..main) new upstream commits, $$(git rev-list --count main..HEAD) of the fork's"; \
	git log --no-decorate --oneline --no-merges --grep='^feat' HEAD..main; \
	echo "Changed on both sides:"; \
	comm -12 <(git diff --name-only $$base HEAD | sort) <(git diff --name-only $$base main | sort) | sed 's/^/  /'

help: ## Show this help
	@awk 'BEGIN { FS = ":.*## " } /^##@ / { printf "\n%s\n", substr($$0, 5); next } \
		/^[a-zA-Z_-]+:.*## / { printf "  %-10s %s\n", $$1, $$2 }' Makefile

# Rewritten only when its content changes, so it doesn't trigger rebuilds.
$(LOCAL_XCCONFIG): FORCE
	@test -n "$(TEAM)" || { echo "ERROR: set TEAM and BUNDLE_ID in local.mk (see local.mk.example)"; exit 1; }
	@test "$(BUNDLE_ID)" != "$(UPSTREAM_BUNDLE_ID)" || { echo "ERROR: BUNDLE_ID is upstream's; set your own in local.mk"; exit 1; }
	@repo=$$(git remote get-url "$$(git config branch.master.remote)" 2>/dev/null | \
		sed -nE 's#^(git@github\.com:|ssh://git@github\.com/|https://github\.com/)([^/]+/[^/]+)$$#\2#p' | sed 's#\.git$$##'); \
	printf '%s\n' '// Generated by `make` from local.mk and git; do not edit.' \
		'ZZ_BUNDLE_ID = $(BUNDLE_ID)' 'DEVELOPMENT_TEAM = $(TEAM)' \
		'// The fork for the Fork row in About: the GitHub repository master pushes to, and the commit.' \
		"ZZ_FORK_REPO = $$repo" "ZZ_FORK_COMMIT = $$(git describe --always --dirty --exclude '*' 2>/dev/null)" > $@.tmp
	@if cmp -s $@.tmp $@; then rm $@.tmp; else mv $@.tmp $@; echo "Wrote $@"; fi

# Fails unless the app is this fork's: its identifier, its team, a valid signature, and no update feed key.
define check_app
app="$(1)"; plist="$$app/Contents/Info.plist"; \
[ -d "$$app" ] || { echo "ERROR: no app at $$app"; exit 1; }; \
id=$$(plutil -extract CFBundleIdentifier raw "$$plist"); \
[ "$$id" = "$(BUNDLE_ID)" ] || { echo "ERROR: $$app is $$id, not $(BUNDLE_ID)"; exit 1; }; \
codesign -dv "$$app" 2>&1 | grep -qx 'TeamIdentifier=$(TEAM)' || { echo "ERROR: $$app is not signed by team $(TEAM)"; exit 1; }; \
codesign --verify --deep --strict "$$app" || exit 1; \
[ -z "$$(plutil -extract SUPublicEDKey raw "$$plist" 2>/dev/null)" ] || { echo "ERROR: $$app would update itself to upstream's release"; exit 1; }; \
echo "$$app: $$id $$(plutil -extract CFBundleShortVersionString raw "$$plist"), signed by $(TEAM), no self-update"
endef

FORCE:

.PHONY: build install run check uninstall debug test project logs clean upstream help FORCE
