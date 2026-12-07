#!/usr/bin/env bash
# Exercise the installer with fake build/signing tools and a temporary app.
# Never stop a real process or write to /Applications.
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/switch-installer-test.XXXXXX")
TEST_DIR="$(cd "$TEST_DIR" && pwd -P)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/project/scripts" "$TEST_DIR/bin" "$TEST_DIR/Applications"
cp "$PROJECT_DIR/scripts/install-local.sh" "$TEST_DIR/project/scripts/"
export MOCK_INSTALL_DIR="$TEST_DIR/Applications"
export MOCK_TCC_LOG="$TEST_DIR/tcc.log"

cat > "$TEST_DIR/bin/xcodegen" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$TEST_DIR/bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$1" == -version ]]; then echo 'Xcode (test fixture)'; exit 0; fi
if [[ "${MOCK_BUILD_FAIL:-0}" == 1 ]]; then exit 24; fi
derived=""
bundle=""
identity=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -quiet) echo 'Do not use Xcode quiet mode for the Release build' >&2; exit 30 ;;
        CODE_SIGN_IDENTITY\[*) echo 'SDK-conditional signing must not be passed on the command line' >&2; exit 27 ;;
        CODE_SIGN_IDENTITY=*) identity="${1#*=}"; shift ;;
        -derivedDataPath) derived="$2"; shift 2 ;;
        PRODUCT_BUNDLE_IDENTIFIER=*) bundle="${1#*=}"; shift ;;
        *) shift ;;
    esac
done
[[ "$identity" == - ]] || { echo 'Expected ad-hoc signing identity' >&2; exit 28; }
app="$derived/Build/Products/Release/Switch.app"
mkdir -p "$app/Contents/MacOS"
printf '#!/usr/bin/env bash\nexit 0\n' > "$app/Contents/MacOS/Switch"
chmod +x "$app/Contents/MacOS/Switch"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle</string>
<key>CFBundleExecutable</key><string>Switch</string>
</dict></plist>
PLIST
printf 'new-build\n' > "$app/build-marker"
echo '** BUILD SUCCEEDED **'
EOF
cat > "$TEST_DIR/bin/codesign" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
app="${!#}"
if [[ "${MOCK_SIGNATURE_FAIL:-0}" == 1 ]]; then exit 25; fi
if [[ "${MOCK_INSTALLED_SIGNATURE_FAIL:-0}" == 1 && "$app" == "$MOCK_INSTALL_DIR/Switch.app" ]]; then exit 26; fi
[[ -f "$app/build-marker" ]]
EOF
cat > "$TEST_DIR/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "$TEST_DIR/bin/xattr" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$TEST_DIR/bin/tccutil" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ $# -eq 3 && "$1" == reset ]]
[[ "$2" == Accessibility || "$2" == ScreenCapture ]]
# The replacement must already be installed when old permissions are reset.
[[ "$(cat "$MOCK_INSTALL_DIR/Switch.app/build-marker")" == new-build ]]
printf '%s %s %s\n' "$@" >> "$MOCK_TCC_LOG"
if [[ "${MOCK_LEGACY_NOT_FOUND:-0}" == 1 && "$3" == com.sanyamgarg.switch.debug ]]; then
    echo 'No such bundle identifier' >&2
    exit 31
fi
if [[ "${MOCK_TCC_FAIL:-0}" == 1 ]]; then exit 29; fi
EOF
chmod +x "$TEST_DIR/bin/"*
export PATH="$TEST_DIR/bin:$PATH"

old_app="$MOCK_INSTALL_DIR/Switch.app"
mkdir -p "$old_app/Contents"
cat > "$old_app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Switch</string>
<key>CFBundleIdentifier</key><string>com.example.previous.switch</string>
</dict></plist>
EOF
printf 'previous-build\n' > "$old_app/build-marker"

run_installer() {
    bash "$TEST_DIR/project/scripts/install-local.sh" --install-dir "$MOCK_INSTALL_DIR" --no-launch "$@" > "$TEST_DIR/output.log" 2>&1
}

assert_previous_app() {
    [[ ! -e "$MOCK_TCC_LOG" ]] || { echo 'Failed install must not reset permissions' >&2; exit 1; }
    [[ "$(cat "$old_app/build-marker")" == previous-build ]] || {
        cat "$TEST_DIR/output.log" >&2
        echo 'Previous app was not preserved' >&2
        exit 1
    }
}

export MOCK_BUILD_FAIL=1
if run_installer; then echo 'Expected build failure' >&2; exit 1; fi
assert_previous_app
export MOCK_BUILD_FAIL=0 MOCK_SIGNATURE_FAIL=1
if run_installer; then echo 'Expected signature failure' >&2; exit 1; fi
assert_previous_app
export MOCK_SIGNATURE_FAIL=0 MOCK_INSTALLED_SIGNATURE_FAIL=1
if run_installer; then echo 'Expected installed signature failure' >&2; exit 1; fi
assert_previous_app
export MOCK_INSTALLED_SIGNATURE_FAIL=0
if ! run_installer; then cat "$TEST_DIR/output.log" >&2; exit 1; fi
[[ "$(cat "$old_app/build-marker")" == new-build ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$old_app/Contents/Info.plist")" == com.sanyamgarg.switch.local ]]
[[ -z "$(find "$MOCK_INSTALL_DIR" -maxdepth 1 -name '.switch-install.*' -print)" ]]
expected=$'reset Accessibility com.example.previous.switch\nreset ScreenCapture com.example.previous.switch\n'
expected+=$'reset Accessibility com.sanyamgarg.switch.local\nreset ScreenCapture com.sanyamgarg.switch.local\n'
expected+=$'reset Accessibility com.sanyamgarg.switch\nreset ScreenCapture com.sanyamgarg.switch\n'
expected+=$'reset Accessibility com.sanyamgarg.switch.debug\nreset ScreenCapture com.sanyamgarg.switch.debug'
[[ "$(cat "$MOCK_TCC_LOG")" == "$expected" ]]
[[ "$(cat "$TEST_DIR/output.log")" == *'Release build completed successfully'* ]]

rm "$MOCK_TCC_LOG"
if ! run_installer --keep-permissions; then cat "$TEST_DIR/output.log" >&2; exit 1; fi
[[ ! -e "$MOCK_TCC_LOG" ]]

# On repeated installs the old app has the same local bundle ID as the new app.
if ! run_installer; then cat "$TEST_DIR/output.log" >&2; exit 1; fi
expected=$'reset Accessibility com.sanyamgarg.switch.local\nreset ScreenCapture com.sanyamgarg.switch.local\n'
expected+=$'reset Accessibility com.sanyamgarg.switch\nreset ScreenCapture com.sanyamgarg.switch\n'
expected+=$'reset Accessibility com.sanyamgarg.switch.debug\nreset ScreenCapture com.sanyamgarg.switch.debug'
[[ "$(cat "$MOCK_TCC_LOG")" == "$expected" ]]
rm "$MOCK_TCC_LOG"

# Additional custom IDs and duplicates must remain scoped to the named app.
if ! run_installer --reset-bundle-id com.example.custom.switch --reset-bundle-id com.example.custom.switch; then cat "$TEST_DIR/output.log" >&2; exit 1; fi
[[ "$(wc -l < "$MOCK_TCC_LOG")" -eq 8 ]]
[[ "$(cat "$MOCK_TCC_LOG")" == *$'reset Accessibility com.example.custom.switch\nreset ScreenCapture com.example.custom.switch' ]]
rm "$MOCK_TCC_LOG"

# Uninstalled legacy IDs can fail to resolve; this must not undo a good install.
export MOCK_LEGACY_NOT_FOUND=1
if ! run_installer; then cat "$TEST_DIR/output.log" >&2; exit 1; fi
[[ "$(cat "$old_app/build-marker")" == new-build ]]
[[ "$(cat "$TEST_DIR/output.log")" == *'No such bundle identifier'* ]]
rm "$MOCK_TCC_LOG"
if run_installer --reset-bundle-id com.sanyamgarg.switch.debug; then echo 'Expected explicitly requested cleanup failure' >&2; exit 1; fi
rm "$MOCK_TCC_LOG"
export MOCK_LEGACY_NOT_FOUND=0

if run_installer --reset-bundle-id '*'; then echo 'Expected invalid bundle ID rejection' >&2; exit 1; fi
[[ ! -e "$MOCK_TCC_LOG" ]]
if run_installer --keep-permissions --reset-bundle-id com.example.custom.switch; then echo 'Expected contradictory options rejection' >&2; exit 1; fi
[[ ! -e "$MOCK_TCC_LOG" ]]
export MOCK_TCC_FAIL=1
if run_installer; then echo 'Expected permission-reset failure to be reported' >&2; exit 1; fi
[[ "$(cat "$old_app/build-marker")" == new-build ]]
[[ -f "$MOCK_TCC_LOG" ]]
[[ -z "$(find "$MOCK_INSTALL_DIR" -maxdepth 1 -name '.switch-install.*' -print)" ]]
echo 'Local installer regression checks passed'
