#!/bin/zsh
# Runs every test suite: all package test targets and the hosted app tests, in one xcodebuild
# invocation (String Catalogs are only compiled by xcodebuild, not by `swift test`).
#   scripts/test.sh                       everything
#   scripts/test.sh ExplorerCore          one package only (its own scheme, own DerivedData)
#   ONLY="ExplorerCoreTests/SorterTests" scripts/test.sh    -only-testing filter for the app scheme
#                                         (a comma-separated list for several: ONLY="A/B,C/D")
#   TEST_PLAN=CI scripts/test.sh          another test plan of the app scheme (AppTests/TestPlans)
set -euo pipefail
ROOT=${0:A:h:h}
cd "$ROOT"
mkdir -p build

if [[ $# -gt 0 ]]; then
  STATUS=0
  for PACKAGE in "$@"; do
    [[ -d "Packages/$PACKAGE" ]] || { echo "✗ Unknown package $PACKAGE"; exit 2; }
    echo "▸ Testing $PACKAGE"
    "$ROOT/scripts/dev/refresh-resource-bundles.sh" "$ROOT/build/dd.noindex/$PACKAGE"
    # A package with a second library product (its test-support target) gets one scheme per
    # product; its test targets are then in the generated "<Package>-Package" scheme.
    SCHEME=$PACKAGE
    (( $(/usr/bin/grep -a -c '\.library(' "Packages/$PACKAGE/Package.swift") > 1 )) && SCHEME="$PACKAGE-Package"
    set +e
    (cd "Packages/$PACKAGE" && xcodebuild -scheme "$SCHEME" -destination 'platform=macOS,arch=arm64' \
      -derivedDataPath "$ROOT/build/dd.noindex/$PACKAGE" -skipMacroValidation -skipPackagePluginValidation \
      test > "$ROOT/build/test-$PACKAGE.log" 2>&1)
    RESULT=$?
    set -e
    "$ROOT/scripts/xcfilter.sh" 60 < "$ROOT/build/test-$PACKAGE.log"
    [[ $RESULT -ne 0 ]] && { echo "✗ $PACKAGE (log: build/test-$PACKAGE.log)"; STATUS=$RESULT; }
  done
  exit $STATUS
fi

command -v xcodegen >/dev/null || { echo "✗ XcodeGen is missing: brew install xcodegen"; exit 1; }
xcodegen generate --quiet
ARGS=()
for FILTER in ${(s:,:)${ONLY:-}}; do ARGS+=("-only-testing:$FILTER"); done
if [[ -n ${TEST_PLAN:-} ]]; then
  ARGS+=(-testPlan "$TEST_PLAN")
  echo "▸ Testing the $TEST_PLAN test plan"
else
  echo "▸ Testing all packages and the app"
fi
scripts/dev/refresh-resource-bundles.sh build/DerivedData.noindex
set +e
xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData.noindex -skipMacroValidation -skipPackagePluginValidation \
  "${ARGS[@]}" test > build/test.log 2>&1
STATUS=$?
set -e
# The hosted tests launch the Debug app from DerivedData, which registers it with Launch Services; only
# the installed copy or build/Products.noindex/MacExplorer.app should handle folders and URLs.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u build/DerivedData.noindex/Build/Products/Debug/MacExplorer.app 2>/dev/null || true
"$ROOT/scripts/xcfilter.sh" 120 < build/test.log
if [[ $STATUS -ne 0 ]]; then
  echo "✗ Tests failed (full log: build/test.log)"
  exit $STATUS
fi
echo "✓ All tests passed"
