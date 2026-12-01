#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Launchpad"
VERSION="1.0.1"
BUILD_DIR="${ROOT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
DMG_STAGING="${BUILD_DIR}/dmg-staging"
DMG_NAME="${APP_NAME}-${VERSION}-macOS.dmg"
DMG_PATH="${BUILD_DIR}/${DMG_NAME}"
VOL_NAME="Launchpad ${VERSION}"

echo "[1/3] Building ${APP_NAME}.app..."
"${ROOT_DIR}/scripts/build_app.sh"

echo "[2/3] Preparing DMG staging directory..."
rm -rf "${DMG_STAGING}" "${DMG_PATH}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"

echo "[3/3] Creating compressed DMG installer..."
hdiutil create \
  -volname "${VOL_NAME}" \
  -srcfolder "${DMG_STAGING}" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "${DMG_PATH}"

rm -rf "${DMG_STAGING}"

echo "Done! Installer created at: ${DMG_PATH}"
ls -lh "${DMG_PATH}"
