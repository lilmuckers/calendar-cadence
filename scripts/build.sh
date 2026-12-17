#!/usr/bin/env bash
# Build Cadence.app into ./build. Usage: scripts/build.sh [--run]
# Builds for this Mac's architecture; set ARCHS="arm64 x86_64" for a universal app (as the release does).
# Set CODESIGN_IDENTITY to a "Developer ID"/"Apple Development" identity to keep the calendar
# permission across rebuilds; the default ad-hoc signature changes each build, so macOS may re-ask.
source "$(dirname "$0")/common.sh"
for arch in "${ARCHS[@]}"; do build_core "$arch"; done

APP="$BUILD/Cadence.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

APP_SOURCES=()
while IFS= read -r f; do APP_SOURCES+=("$f"); done \
  < <(find "$ROOT/Sources/Cadence" "$ROOT/Sources/CadenceShared" "$ROOT/Sources/CadenceArt" -name '*.swift')
build_executable "$APP/Contents/MacOS/Cadence" "${OPT[@]}" -parse-as-library -module-name Cadence \
  -framework AppKit -framework SwiftUI -framework EventKit -framework MapKit \
  -framework CoreLocation -framework ServiceManagement -framework Network -framework CoreBluetooth -framework CoreImage -framework MediaPlayer -framework AVFoundation \
  "${APP_SOURCES[@]}"

cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
# Version from the newest release tag (or the release workflow's VERSION / BUILD_NUMBER), so About is right.
source "$ROOT/scripts/version.sh"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
echo "Version $VERSION ($BUILD_NUMBER)"
[[ -f "$ROOT/Support/AppIcon.icns" ]] && cp "$ROOT/Support/AppIcon.icns" "$APP/Contents/Resources/"

# Optional built-in Google OAuth client and Microsoft app registration, so users can just click "Sign in with Google".
# Read from the environment, or from the git-ignored Support/Secrets.env. Never committed.
if [[ -f "$ROOT/Support/Secrets.env" ]]; then
  # shellcheck disable=SC1091
  set -a; source "$ROOT/Support/Secrets.env"; set +a
fi
if [[ -n "${GOOGLE_CLIENT_ID:-}" && -n "${GOOGLE_CLIENT_SECRET:-}" ]]; then
  PLIST="$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :CadenceGoogleClientID string $GOOGLE_CLIENT_ID" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CadenceGoogleClientSecret string $GOOGLE_CLIENT_SECRET" "$PLIST"
  echo "Bundled Google OAuth client (${GOOGLE_CLIENT_ID:0:12}…)"
else
  echo "No Google OAuth client bundled; users enter their own in Settings → Accounts"
fi
if [[ -n "${MICROSOFT_CLIENT_ID:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Add :CadenceMicrosoftClientID string $MICROSOFT_CLIENT_ID" "$APP/Contents/Info.plist"
  echo "Bundled Microsoft app registration (${MICROSOFT_CLIENT_ID:0:8}…)"
else
  echo "No Microsoft app registration bundled; users enter their own in Settings → Accounts"
fi
if [[ -n "${SLACK_CLIENT_ID:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Add :CadenceSlackClientID string $SLACK_CLIENT_ID" "$APP/Contents/Info.plist"
  echo "Bundled Slack app (${SLACK_CLIENT_ID:0:8}…)"
fi

# Notarization needs a secure timestamp; ad-hoc signatures can't have one.
SIGN_FLAGS=(--force --options runtime)
[[ -n "${CODESIGN_IDENTITY:-}" ]] && SIGN_FLAGS+=(--timestamp)

# stdio MCP helper for AI assistants (relays to the app's Unix socket).
build_executable "$APP/Contents/MacOS/cadence-mcp" "${OPT[@]}" -module-name CadenceMCP \
  "$ROOT/Sources/CadenceMCP/main.swift"
codesign "${SIGN_FLAGS[@]}" --identifier com.cadence.calendarmonitor.mcp \
  --sign "${CODESIGN_IDENTITY:--}" "$APP/Contents/MacOS/cadence-mcp"

# Watches the app and reopens it after a crash (see CrashReporter.swift).
build_executable "$APP/Contents/MacOS/cadence-watchdog" "${OPT[@]}" -module-name CadenceWatchdog \
  "$ROOT/Sources/CadenceWatchdog/main.swift"
codesign "${SIGN_FLAGS[@]}" --identifier com.cadence.calendarmonitor.watchdog \
  --sign "${CODESIGN_IDENTITY:--}" "$APP/Contents/MacOS/cadence-watchdog"

codesign "${SIGN_FLAGS[@]}" --sign "${CODESIGN_IDENTITY:--}" \
  --entitlements "$ROOT/Support/Cadence.entitlements" "$APP"

echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Cadence"))"
if [[ "${1:-}" == "--run" ]]; then
  pkill -x Cadence 2>/dev/null || true
  open "$APP"
fi
