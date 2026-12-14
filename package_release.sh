#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="AGYSpark"
ARCH="arm64"
VERSION="$(tr -d '[:space:]' < "${PROJECT_DIR}/VERSION")"
APP_BUNDLE="${AGYDESK_APP_BUNDLE_OVERRIDE:-${PROJECT_DIR}/${APP_NAME}.app}"
ICON_ICNS="${PROJECT_DIR}/Assets/AppIcon.icns"

DMG_FINAL="${PROJECT_DIR}/${APP_NAME}-${VERSION}-${ARCH}.dmg"
ZIP_FINAL="${PROJECT_DIR}/${APP_NAME}-${VERSION}-${ARCH}.zip"
ZIP_SHA256="${ZIP_FINAL}.sha256"
COMBINED_SHA256="${PROJECT_DIR}/${APP_NAME}-${VERSION}-${ARCH}.sha256"

DMG_TMP_RW="${PROJECT_DIR}/.build/${APP_NAME}-rw.dmg"
STAGING_DIR="${PROJECT_DIR}/.build/dmg_staging"
ZIP_STAGE_ROOT="${PROJECT_DIR}/.build/zip_staging"
ZIP_STAGE_FOLDER="${ZIP_STAGE_ROOT}/${APP_NAME}-${VERSION}"

# 1. Build latest release .app & sync /Applications/AGYSpark.app
"${PROJECT_DIR}/build_app.sh"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "Error: ${APP_BUNDLE} not found" >&2
    exit 1
fi

echo "Staging DMG & ZIP contents for v${VERSION}..."
rm -rf "${STAGING_DIR}" "${ZIP_STAGE_ROOT}" "${DMG_TMP_RW}" "${DMG_FINAL}" "${ZIP_FINAL}" "${ZIP_SHA256}" "${COMBINED_SHA256}"
mkdir -p "${STAGING_DIR}" "${ZIP_STAGE_FOLDER}"

# Populate DMG staging folder
cp -R "${APP_BUNDLE}" "${STAGING_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGING_DIR}/Applications"
if [[ -f "${ICON_ICNS}" ]]; then
    cp "${ICON_ICNS}" "${STAGING_DIR}/.VolumeIcon.icns"
fi

# Populate ZIP staging folder (used by native AppUpdaterService)
cp -R "${APP_BUNDLE}" "${ZIP_STAGE_FOLDER}/${APP_NAME}.app"
ln -s /Applications "${ZIP_STAGE_FOLDER}/Applications"

echo "Creating ZIP archive..."
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "${ZIP_STAGE_FOLDER}" "${ZIP_FINAL}"
(cd "${PROJECT_DIR}" && /usr/bin/shasum -a 256 "$(basename "${ZIP_FINAL}")" > "${ZIP_SHA256}")

echo "Creating writable DMG..."
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDRW \
    -fs HFS+ \
    "${DMG_TMP_RW}" >/dev/null

MOUNT_POINT="/Volumes/${APP_NAME}"
if [[ -d "${MOUNT_POINT}" ]]; then
    hdiutil detach "${MOUNT_POINT}" -force >/dev/null 2>&1 || true
fi

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "${DMG_TMP_RW}")"
DEVICE="$(echo "${ATTACH_OUT}" | awk '/^\/dev\// {print $1; exit}')"
MOUNT_DIR="$(echo "${ATTACH_OUT}" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -n "${MOUNT_DIR}" && -f "${MOUNT_DIR}/.VolumeIcon.icns" ]]; then
    if command -v SetFile >/dev/null 2>&1; then
        SetFile -a C "${MOUNT_DIR}" || true
        SetFile -a V "${MOUNT_DIR}/.VolumeIcon.icns" || true
    fi
fi

sync
if [[ -n "${DEVICE}" ]]; then
    hdiutil detach "${DEVICE}" -quiet || hdiutil detach "${DEVICE}" -force -quiet || true
fi

echo "Compressing final read-only DMG (UDZO)..."
hdiutil convert "${DMG_TMP_RW}" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "${DMG_FINAL}" >/dev/null

rm -rf "${STAGING_DIR}" "${ZIP_STAGE_ROOT}" "${DMG_TMP_RW}"

echo "Verifying DMG integrity..."
hdiutil verify "${DMG_FINAL}" >/dev/null

(cd "${PROJECT_DIR}" && /usr/bin/shasum -a 256 "$(basename "${DMG_FINAL}")" "$(basename "${ZIP_FINAL}")" > "${COMBINED_SHA256}")

echo "Packages ready:"
ls -lh "${DMG_FINAL}" "${ZIP_FINAL}" "${ZIP_SHA256}" "${COMBINED_SHA256}"
echo "Checksums:"
cat "${COMBINED_SHA256}"
