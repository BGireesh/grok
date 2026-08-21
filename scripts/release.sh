#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ARCHIVE_PATH="$ROOT/build/Grok.xcarchive"
EXPORT_PATH="$ROOT/build/export"
EXPORT_PLIST="$ROOT/build/ExportOptions.plist"
APP_PATH="$EXPORT_PATH/Grok.app"
ZIP_PATH="$ROOT/build/Grok.zip"

usage() {
  cat <<'EOF'
Usage: scripts/release.sh

Builds a Release archive of Grok and submits it for notarization.

Notarization requires APPLE_TEAM_ID and a Developer ID Application certificate.
Do not fake notarization.

  DRY_RUN=1    generate the Xcode project and exit 0 without archiving or notarizing
  --help       show this help and exit 0
EOF
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 0
fi

if ! command -v xcodegen >/dev/null; then
  echo "xcodegen is required. Install with: brew install xcodegen" >&2
  exit 1
fi

if [[ "${DRY_RUN:-}" == "1" ]]; then
  xcodegen generate
  echo "DRY_RUN=1: generated the Xcode project; skipping archive and notarization."
  echo "Would run: xcodebuild -scheme Grok -configuration Release -archivePath build/Grok.xcarchive archive"
  echo "Would run: xcodebuild -exportArchive -archivePath build/Grok.xcarchive -exportPath build/export -exportOptionsPlist build/ExportOptions.plist"
  echo "Would run: xcrun notarytool submit build/Grok.zip --wait && xcrun stapler staple build/export/Grok.app"
  echo "Notarization requires APPLE_TEAM_ID and a Developer ID Application certificate."
  exit 0
fi

if [[ -z "${APPLE_TEAM_ID:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -F "Developer ID Application" >/dev/null; then
  echo "Set APPLE_TEAM_ID and Developer ID cert"
  exit 1
fi

xcodegen generate

mkdir -p "$ROOT/build"

cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>developer-id</string>
	<key>teamID</key>
	<string>${APPLE_TEAM_ID}</string>
	<key>signingStyle</key>
	<string>manual</string>
	<key>signingCertificate</key>
	<string>Developer ID Application</string>
</dict>
</plist>
EOF

xcodebuild \
  -scheme Grok \
  -configuration Release \
  -archivePath "$ARCHIVE_PATH" \
  archive \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
  CODE_SIGN_IDENTITY="Developer ID Application" \
  CODE_SIGN_STYLE=Manual

xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST"

ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"

if [[ -n "${NOTARYTOOL_PROFILE:-}" ]]; then
  xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARYTOOL_PROFILE" --wait
  xcrun stapler staple "$APP_PATH"
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_PASSWORD:-}" ]]; then
  xcrun notarytool submit "$ZIP_PATH" \
    --apple-id "$APPLE_ID" \
    --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_PASSWORD" \
    --wait
  xcrun stapler staple "$APP_PATH"
else
  echo "Archive exported to $EXPORT_PATH"
  echo "Notarization was not submitted. Run:"
  echo "  xcrun notarytool submit $ZIP_PATH --keychain-profile <profile> --wait"
  echo "  xcrun stapler staple $APP_PATH"
  exit 1
fi
