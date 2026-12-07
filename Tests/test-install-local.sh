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
chmod +x "$TEST_DIR/bin/"*
export PATH="$TEST_DIR/bin:$PATH"

old_app="$MOCK_INSTALL_DIR/Switch.app"
mkdir -p "$old_app/Contents"
cat > "$old_app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Switch</string>
</dict></plist>
EOF
printf 'previous-build\n' > "$old_app/build-marker"

run_installer() {
    bash "$TEST_DIR/project/scripts/install-local.sh" --install-dir "$MOCK_INSTALL_DIR" --no-launch > "$TEST_DIR/output.log" 2>&1
}

assert_previous_app() {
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
echo 'Local installer regression checks passed'
