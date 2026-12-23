#!/usr/bin/env bash
# Builds a Release copy of the macOS app and zips it for sharing (AirDrop, email, etc.).
# Free distribution: the app is ad-hoc signed, not notarized, so the recipient must
# allow it once via System Settings → Privacy & Security → "Open Anyway".
#
# Usage: scripts/build-mac-release.sh [output-dir]   (default: ~/Desktop)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-$HOME/Desktop}"
BUILD_DIR="$ROOT/build/release"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

cd "$ROOT"

# The .xcodeproj is generated from project.yml and not checked in.
if [[ ! -d LSATStudyAgent.xcodeproj ]]; then
  command -v xcodegen >/dev/null || { echo "xcodegen not found: brew install xcodegen" >&2; exit 1; }
  xcodegen generate
fi

VERSION="$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' project.yml | head -1)"
VERSION="${VERSION:-dev}"

echo "Building LSATStudyAgent $VERSION (Release, macOS)…"
xcodebuild -project LSATStudyAgent.xcodeproj -scheme LSATStudyAgent \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGNING_REQUIRED=NO \
  -quiet build

APP="$BUILD_DIR/Build/Products/Release/LSATStudyAgent.app"
[[ -d "$APP" ]] || { echo "Build output not found at $APP" >&2; exit 1; }

mkdir -p "$OUT_DIR"
ZIP="$OUT_DIR/LSATStudy-$VERSION-mac.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

cat <<EOF

Done: $ZIP

Send it, then on the other Mac:
  1. Unzip and drag LSATStudyAgent into Applications.
  2. Open it once (macOS will block it).
  3. System Settings → Privacy & Security → scroll down → "Open Anyway".
EOF
