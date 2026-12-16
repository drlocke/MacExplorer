# MacExplorer — common tasks. See README.md and docs/DEVELOPMENT.md.
PACKAGES := $(shell cut -d'|' -f1 scripts/packages.txt)

.PHONY: all project build debug test $(addprefix test-,$(PACKAGES)) test-app test-ci perf install install-cli uninstall dmg signed-dmg run \
        clean icon lint l10n-check snapshots docs logs signing-identity help

all: build test

help:
	@echo "make build        Release build (universal) → build/Products.noindex/MacExplorer.app"
	@echo "make debug        Debug build (arm64)"
	@echo "make project      Generate MacExplorer.xcodeproj from project.yml (xcodegen; the scripts do it themselves)"
	@echo "make test         All package tests and hosted app tests (after the CHECK.md suite check)"
	@echo "make test-<Pkg>   Tests of one package, e.g. make test-ExplorerCore"
	@echo "make test-app     Only the hosted app tests (MacExplorerTests)"
	@echo "make test-ci      The CI test plan: package tests without windows, no coverage"
	@echo "make perf         Performance test plan (Release-based, reference machine; run alone on an idle Mac)"
	@echo "make run          Build (debug) and launch"
	@echo "make install      Build and install to /Applications (PREFIX=… to override)"
	@echo "make install-cli  Install the mxopen command to /usr/local/bin (CLI_PREFIX=… to override)"
	@echo "make uninstall    Reset the integration, remove the installed app and mxopen (PURGE=1 also removes settings and data)"
	@echo "make uninstall-cli  Remove only the mxopen command from CLI_PREFIX, and only when it is MacExplorer's"
	@echo "make dmg          Build build/MacExplorer-<version>.dmg (ad hoc signed, not notarized)"
	@echo "make signed-dmg   DISTRIBUTION build, signed DMG; notarized with NOTARY_PROFILE (scripts/sign-release.sh)"
	@echo "make bump VERSION=x.y.z [BUILD=n]  Next version in project.yml and CHANGELOG.md (DRY_RUN=1)"
	@echo "make lint         Static checks (localization, forbidden patterns, traceability, layering)"
	@echo "make l10n-check   Localization completeness check"
	@echo "make snapshots    Render UI snapshots (en/de, light/dark) into build/snapshots"
	@echo "make docs         Regenerate the reference docs, render build/docs/ (HTML), check links (SCREENSHOTS=1: also docs/images)"
	@echo "make icon         Check the app icon (actool) and render previews"
	@echo "make logs         Stream the app's log (subsystem de.macexplorer)"
	@echo "make signing-identity  Create the local \"MacExplorer Local Signing\" identity (privacy permissions survive rebuilds)"
	@echo "make reset-dev    List stale Launch Services records of build copies (APPLY=1 removes them)"
	@echo "make clean        Remove build output and the generated Xcode project"

project:
	xcodegen generate

build:
	scripts/build.sh

debug:
	CONFIG=Debug scripts/build.sh

# A11Y-G136: every suite named in a CHECK.md "Verified by" line exists and runs in the test plan.
test:
	swift scripts/traceability.swift --suites
	scripts/test.sh

$(addprefix test-,$(PACKAGES)):
	scripts/test.sh $(@:test-%=%)

test-app:
	ONLY=MacExplorerTests scripts/test.sh

# The test job of .github/workflows/ci.yml (AppTests/TestPlans/CI.xctestplan).
test-ci:
	TEST_PLAN=CI scripts/test.sh

# VIEWS-G286: the Performance test plan; it selects its Swift Testing tests by the .performance tag.
perf:
	xcodegen generate --quiet
	xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorerPerformance -destination 'platform=macOS,arch=arm64' \
		-derivedDataPath build/dd.noindex/Performance -skipMacroValidation -skipPackagePluginValidation \
		-only-test-configuration 'Reference machine' ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES test

run: debug
	open build/Products.noindex/MacExplorer.app

install: build
	scripts/install.sh

# mxopen (DEV-129): opens folders in MacExplorer from the command line.
CLI_PREFIX ?= /usr/local/bin
install-cli:
	@mkdir -p "$(CLI_PREFIX)"
	install -m 755 App/CommandLine/mxopen "$(CLI_PREFIX)/mxopen"
	@echo "✓ Installed $(CLI_PREFIX)/mxopen"

uninstall:
	CLI_PREFIX="$(CLI_PREFIX)" scripts/uninstall.sh

.PHONY: uninstall-cli
uninstall-cli:
	CLI_PREFIX="$(CLI_PREFIX)" scripts/uninstall.sh --cli-only

dmg: build
	SKIP_BUILD=1 scripts/make-dmg.sh

# What the release workflow publishes; needs a signing certificate, notarizes with notary credentials (docs/RELEASING.md).
signed-dmg:
	DISTRIBUTION=1 scripts/build.sh
	scripts/sign-release.sh

.PHONY: bump
bump:
	@if [ -z "$(VERSION)" ]; then echo "Usage: make bump VERSION=x.y.z [BUILD=n] [DRY_RUN=1]"; exit 2; fi
	scripts/bump-version.sh "$(VERSION)" $(if $(BUILD),--build "$(BUILD)") $(if $(DRY_RUN),--dry-run)

icon:
	scripts/render-icon.sh

lint:
	scripts/lint.sh

l10n-check:
	swift scripts/l10n-check.swift

snapshots: debug
	scripts/snapshots.sh

docs:
	scripts/render-docs.sh

logs:
	log stream --level debug --predicate 'subsystem == "de.macexplorer"'

signing-identity:
	scripts/create-signing-identity.sh

# Maintenance (docs/DEVELOPMENT.md "Cleaning up a development Mac").
.PHONY: reset-dev
reset-dev:
	scripts/dev/reset-dev.sh $(if $(APPLY),--apply)

clean:
	rm -rf build MacExplorer.xcodeproj
