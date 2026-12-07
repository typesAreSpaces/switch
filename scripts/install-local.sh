#!/usr/bin/env bash
# Rebuild and replace the installed Switch without deleting preferences.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="/Applications"
BUNDLE_ID="com.sanyamgarg.switch.local"
SIGNING_IDENTITY="-"
TEAM_ID=""
NOTARY_PROFILE=""
LAUNCH=1
STAGING_DIR=""
BACKUP_APP=""
REPLACEMENT_STARTED=0
INSTALLED=0
USE_SUDO=0
RESET_PERMISSIONS=1
OLD_BUNDLE_ID=""
PERMISSION_RESET_FAILED=0
# A sentinel keeps empty array expansion compatible with macOS Bash 3 + nounset.
EXTRA_RESET_BUNDLE_IDS=("")

usage() {
    cat <<'EOF'
Usage: bash scripts/install-local.sh [options]

Builds Release, signs and verifies it, stops the current user's Switch process,
and replaces Switch.app. A failed replacement restores the previous app.

  --install-dir DIR       Destination directory (default: /Applications)
  --bundle-id ID          Stable local bundle ID (default: com.sanyamgarg.switch.local)
  --sign-identity NAME    Signing certificate name (default: - for ad-hoc signing)
  --team-id ID            Apple Developer team ID, if required by your certificate
  --notary-profile NAME   Notarize using stored notarytool credentials; requires
                          a Developer ID Application signing identity
  --no-launch            Install without launching the rebuilt app
  --keep-permissions     Keep the previous app's privacy permissions (by default
                          Accessibility and Screen Recording are reset)
  --reset-bundle-id ID    Also reset a previous custom Switch bundle ID (repeatable)
  -h, --help             Show this help

Requires full Xcode and XcodeGen (brew install xcodegen).
Set DEVELOPER_DIR to use an Xcode installation other than the selected one.
Local ad-hoc builds do not require an Apple Developer account. After replacement,
grant Accessibility and Screen Recording to the new app in System Settings.
EOF
}

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }
log() { printf '\n==> %s\n' "$*"; }
need_value() { [[ $# -ge 2 && -n "$2" ]] || die "$1 requires a value"; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --install-dir) need_value "$@"; INSTALL_DIR="$2"; shift 2 ;;
        --bundle-id) need_value "$@"; BUNDLE_ID="$2"; shift 2 ;;
        --sign-identity) need_value "$@"; SIGNING_IDENTITY="$2"; shift 2 ;;
        --team-id) need_value "$@"; TEAM_ID="$2"; shift 2 ;;
        --notary-profile) need_value "$@"; NOTARY_PROFILE="$2"; shift 2 ;;
        --no-launch) LAUNCH=0; shift ;;
        --keep-permissions) RESET_PERMISSIONS=0; shift ;;
        --reset-bundle-id) need_value "$@"; EXTRA_RESET_BUNDLE_IDS+=("$2"); shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; die "Unknown option: $1" ;;
    esac
done

[[ "$(uname -s)" == Darwin ]] || die "This installer requires macOS."
[[ "$EUID" -ne 0 ]] || die "Run as your normal user, without sudo. The script requests sudo for installation if needed."
[[ "$INSTALL_DIR" == /* && "$INSTALL_DIR" != *$'\n'* ]] || die "--install-dir must be an absolute path."
[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || die "Invalid bundle identifier: $BUNDLE_ID"
for reset_id in "${EXTRA_RESET_BUNDLE_IDS[@]}"; do
    [[ -n "$reset_id" ]] || continue
    [[ "$reset_id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || die "Invalid permission-reset bundle identifier: $reset_id"
done
if [[ "$RESET_PERMISSIONS" -eq 0 && "${#EXTRA_RESET_BUNDLE_IDS[@]}" -gt 1 ]]; then
    die "--keep-permissions cannot be combined with --reset-bundle-id."
fi
if [[ -n "$NOTARY_PROFILE" && "$SIGNING_IDENTITY" == - ]]; then
    die "Notarization requires --sign-identity with your Developer ID Application certificate."
fi

command -v xcodegen >/dev/null || die "Install XcodeGen first: brew install xcodegen"
command -v xcodebuild >/dev/null || die "Install full Xcode, launch it once, and accept its license."
if ! xcodebuild -version >/dev/null 2>&1; then
    if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    fi
    xcodebuild -version >/dev/null 2>&1 || die "Full Xcode is required. Install and launch Xcode, then run: sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer"
fi

BUILD_DIR="$PROJECT_DIR/build/local-install"
BUILT_APP="$BUILD_DIR/DerivedData/Build/Products/Release/Switch.app"
BUILD_LOG="$BUILD_DIR/build.log"
mkdir -p "$BUILD_DIR"

log "Generating the Xcode project"
xcodegen generate --spec "$PROJECT_DIR/project.yml" --project "$PROJECT_DIR"

HARDENED_RUNTIME=YES
SIGN_FLAGS="--timestamp"
if [[ "$SIGNING_IDENTITY" == - ]]; then
    # Local ad-hoc binaries have no Team ID for hardened library validation.
    HARDENED_RUNTIME=NO
    SIGN_FLAGS="--timestamp=none"
fi

log "Building and signing Release (the installed app is still untouched)"
# Xcode 27 can emit a false SwiftCompile "exit code 0" error with -quiet.
# Keep the full output and the actual exit status (pipefail) in the build log.
if ! xcodebuild \
    -project "$PROJECT_DIR/Switch.xcodeproj" \
    -scheme Switch \
    -configuration Release \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    "PRODUCT_BUNDLE_IDENTIFIER=$BUNDLE_ID" \
    CODE_SIGN_STYLE=Manual \
    "DEVELOPMENT_TEAM=$TEAM_ID" \
    "CODE_SIGN_IDENTITY=$SIGNING_IDENTITY" \
    CODE_SIGNING_ALLOWED=YES \
    CODE_SIGNING_REQUIRED=YES \
    "ENABLE_HARDENED_RUNTIME=$HARDENED_RUNTIME" \
    "OTHER_CODE_SIGN_FLAGS=$SIGN_FLAGS" \
    build 2>&1 | tee "$BUILD_LOG"; then
    die "Build failed; the installed app was not changed. See $BUILD_LOG"
fi
log "Release build completed successfully"

[[ -x "$BUILT_APP/Contents/MacOS/Switch" ]] || die "The build did not produce a runnable Switch.app."
ACTUAL_BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$BUILT_APP/Contents/Info.plist")
[[ "$ACTUAL_BUNDLE_ID" == "$BUNDLE_ID" ]] || die "Built app has unexpected bundle identifier: $ACTUAL_BUNDLE_ID"

# Scope quarantine removal to this locally built app; do not alter Gatekeeper.
xattr -dr com.apple.quarantine "$BUILT_APP" 2>/dev/null || true
codesign --verify --deep --strict "$BUILT_APP"

if [[ -n "$NOTARY_PROFILE" ]]; then
    log "Notarizing the signed app"
    NOTARY_ZIP="$BUILD_DIR/Switch-notarize.zip"
    /usr/bin/ditto -c -k --keepParent "$BUILT_APP" "$NOTARY_ZIP"
    xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$BUILT_APP"
    xcrun stapler validate "$BUILT_APP"
    spctl --assess --type execute --verbose=2 "$BUILT_APP"
fi

install_command() {
    if [[ "$USE_SUDO" -eq 1 ]]; then sudo "$@"; else "$@"; fi
}

cleanup() {
    local status=$?
    trap - EXIT INT TERM
    if [[ "$INSTALLED" -eq 0 ]] && { [[ "$REPLACEMENT_STARTED" -eq 1 ]] || [[ -n "$BACKUP_APP" && ( -e "$BACKUP_APP" || -L "$BACKUP_APP" ) ]]; }; then
        printf '\nInstallation failed; restoring the previous app.\n' >&2
        if [[ -e "$DESTINATION" || -L "$DESTINATION" ]]; then
            if ! install_command /bin/rm -rf "$DESTINATION"; then
                printf 'Could not remove the incomplete install. Backup retained at: %s\n' "$BACKUP_APP" >&2
                exit 1
            fi
        fi
        if [[ -n "$BACKUP_APP" && ( -e "$BACKUP_APP" || -L "$BACKUP_APP" ) ]]; then
            if ! install_command /bin/mv "$BACKUP_APP" "$DESTINATION"; then
                printf 'Could not restore the previous app. Backup retained at: %s\n' "$BACKUP_APP" >&2
                exit 1
            fi
        fi
    fi
    if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
        install_command /bin/rm -rf "$STAGING_DIR" || true
    fi
    exit "$status"
}

# Prompt for filesystem access only after a successful, verified build.
if [[ ! -d "$INSTALL_DIR" ]]; then
    if ! mkdir -p "$INSTALL_DIR" 2>/dev/null; then
        USE_SUDO=1
        sudo /bin/mkdir -p "$INSTALL_DIR"
    fi
fi
INSTALL_DIR="$(cd "$INSTALL_DIR" && pwd -P)"
DESTINATION="$INSTALL_DIR/Switch.app"
if [[ ! -w "$INSTALL_DIR" || ( -d "$DESTINATION" && ! -w "$DESTINATION" ) ]]; then
    USE_SUDO=1
    sudo -v
fi
if [[ -e "$DESTINATION" || -L "$DESTINATION" ]]; then
    EXISTING_EXECUTABLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$DESTINATION/Contents/Info.plist" 2>/dev/null) \
        || die "Existing $DESTINATION is not a readable app bundle."
    [[ "$EXISTING_EXECUTABLE" == Switch ]] || die "Refusing to replace an app whose executable is not Switch."
    if [[ "$RESET_PERMISSIONS" -eq 1 ]]; then
        OLD_BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DESTINATION/Contents/Info.plist" 2>/dev/null) \
            || die "Cannot identify the old app for permission cleanup. Use --keep-permissions to skip cleanup."
        [[ "$OLD_BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] \
            || die "Refusing to reset permissions for an invalid bundle identifier."
    fi
fi
if [[ "$RESET_PERMISSIONS" -eq 1 ]]; then
    command -v tccutil >/dev/null || die "tccutil is required to reset Switch permissions."
fi

STAGING_DIR=$(install_command /usr/bin/mktemp -d "$INSTALL_DIR/.switch-install.XXXXXX")
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
STAGED_APP="$STAGING_DIR/Switch.app"
install_command /usr/bin/ditto "$BUILT_APP" "$STAGED_APP"
install_command codesign --verify --deep --strict "$STAGED_APP"

log "Stopping the current user's Switch process"
CURRENT_UID=$(id -u)
while IFS= read -r pid; do
    [[ -n "$pid" ]] && kill -TERM "$pid" 2>/dev/null || true
done < <(pgrep -u "$CURRENT_UID" -x Switch || true)
for ((attempt = 0; attempt < 50; attempt++)); do
    if ! pgrep -u "$CURRENT_UID" -x Switch >/dev/null; then break; fi
    sleep 0.2
done
while IFS= read -r pid; do
    [[ -n "$pid" ]] && kill -KILL "$pid" 2>/dev/null || true
done < <(pgrep -u "$CURRENT_UID" -x Switch || true)
if pgrep -u "$CURRENT_UID" -x Switch >/dev/null; then die "Switch is still running; the installed app was not changed."; fi

log "Replacing $DESTINATION"
if [[ -e "$DESTINATION" || -L "$DESTINATION" ]]; then
    BACKUP_APP="$STAGING_DIR/Previous-Switch.app"
    install_command /bin/mv "$DESTINATION" "$BACKUP_APP"
fi
REPLACEMENT_STARTED=1
install_command /bin/mv "$STAGED_APP" "$DESTINATION"
codesign --verify --deep --strict "$DESTINATION"
INSTALLED=1

if [[ "$RESET_PERMISSIONS" -eq 1 ]]; then
    log "Resetting current and legacy Switch privacy approvals"
    # Run as the logged-in user, even when filesystem installation needed sudo.
    # Do this after verification so rollback never revokes the old app's grants.
    RESET_IDS=("$OLD_BUNDLE_ID" com.sanyamgarg.switch.local com.sanyamgarg.switch com.sanyamgarg.switch.debug "${EXTRA_RESET_BUNDLE_IDS[@]}")
    SEEN_RESET_IDS=("")
    for reset_id in "${RESET_IDS[@]}"; do
        [[ -n "$reset_id" ]] || continue
        already_reset=0
        for seen_id in "${SEEN_RESET_IDS[@]}"; do
            if [[ "$seen_id" == "$reset_id" ]]; then already_reset=1; break; fi
        done
        [[ "$already_reset" -eq 0 ]] || continue
        SEEN_RESET_IDS+=("$reset_id")
        required_reset=0
        if [[ "$reset_id" == "$OLD_BUNDLE_ID" ]]; then required_reset=1; fi
        for extra_id in "${EXTRA_RESET_BUNDLE_IDS[@]}"; do
            if [[ "$reset_id" == "$extra_id" ]]; then required_reset=1; fi
        done
        for service in Accessibility ScreenCapture; do
            if reset_output=$(tccutil reset "$service" "$reset_id" 2>&1); then
                printf '%s\n' "$reset_output"
            else
                if [[ "$required_reset" -eq 1 ]]; then PERMISSION_RESET_FAILED=1; fi
                printf 'Could not reset %s for %s: %s\n' "$service" "$reset_id" "$reset_output" >&2
                printf 'Retry: tccutil reset %s %s\n' "$service" "$reset_id" >&2
            fi
        done
    done
    printf 'Approval resets do not guarantee every stale Privacy list row disappears.\n'
    printf 'If old Switch rows remain, reopen System Settings > Privacy & Security, select the old row and use the remove (-) button where available.\n'
    printf 'Launching the new Switch can immediately add a new row with the same display name. Use --no-launch to inspect cleanup before launching.\n'
fi

log "Installed $DESTINATION"
printf 'Bundle ID: %s\n' "$BUNDLE_ID"
printf 'Preferences were preserved. Grant Accessibility and Screen Recording in System Settings if prompted.\n'
if [[ "$SIGNING_IDENTITY" == - ]]; then
    printf 'Signed for local use (ad-hoc); this is not an Apple-notarized distribution build.\n'
fi
if [[ "$LAUNCH" -eq 1 ]]; then open "$DESTINATION"; fi
if [[ "$PERMISSION_RESET_FAILED" -eq 1 ]]; then exit 1; fi
