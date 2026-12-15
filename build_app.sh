#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="AGYSpark"
APP_VERSION="0.4.2"
if [[ -f "${PROJECT_DIR}/VERSION" ]]; then
    APP_VERSION="$(tr -d '[:space:]' < "${PROJECT_DIR}/VERSION")"
fi
APP_BUNDLE="${AGYDESK_APP_BUNDLE_OVERRIDE:-${PROJECT_DIR}/${APP_NAME}.app}"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICON_ICNS="${PROJECT_DIR}/Assets/AppIcon.icns"

echo "Building ${APP_NAME} v${APP_VERSION} (release)..."
cd "${PROJECT_DIR}"

# CommandLineTools with MacOSX27.sdk omits Xcode's SwiftUIMacros plugin; fall back to MacOSX26.sdk when present
if [[ -z "${SDKROOT:-}" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
    if [[ ! -e "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]]; then
        export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    fi
fi

if [[ -n "${SWIFTPM_BUILD_FLAGS:-}" ]]; then
    swift build -c release ${SWIFTPM_BUILD_FLAGS}
else
    swift build -c release
fi

BIN_PATH="${PROJECT_DIR}/.build/release/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

if [[ -f "${ICON_ICNS}" ]]; then
    cp "${ICON_ICNS}" "${RESOURCES_DIR}/AppIcon.icns"
fi

for logo in logo-gemini.png logo-claude.png; do
    if [[ -f "${PROJECT_DIR}/Assets/${logo}" ]]; then
        cp "${PROJECT_DIR}/Assets/${logo}" "${RESOURCES_DIR}/${logo}"
    fi
done

cat > "${CONTENTS_DIR}/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>AGYSpark</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.dwh.AGYSpark</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AGYSpark</string>
    <key>CFBundleDisplayName</key>
    <string>AGYSpark</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>9</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>CFBundleURLName</key>
            <string>com.dwh.AGYSpark.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>agyspark</string>
                <string>agydesk</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

resolve_signing_identity() {
    if [[ -n "${AGYDESK_CODESIGN_IDENTITY:-}" ]]; then
        echo "${AGYDESK_CODESIGN_IDENTITY}"
        return
    fi

    local identities
    identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"

    local hash=""
    hash="$(echo "${identities}" | awk '/"Developer ID Application:/ {print $2; exit}')"
    if [[ -n "${hash}" ]]; then
        echo "${hash}"
        return
    fi

    hash="$(echo "${identities}" | awk '/"Apple Development:/ {print $2; exit}')"
    if [[ -n "${hash}" ]]; then
        echo "${hash}"
        return
    fi

    echo "-"
}

SIGN_IDENTITY="$(resolve_signing_identity)"
if [[ "${SIGN_IDENTITY}" == "-" ]]; then
    echo "Warning: No code-signing certificate found; falling back to ad-hoc signing."
    codesign --force --deep --sign - "${APP_BUNDLE}"
else
    echo "Signing ${APP_BUNDLE} with stable certificate (${SIGN_IDENTITY})..."
    if ! codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"; then
        echo "Warning: Stable certificate signing failed; falling back to ad-hoc signing." >&2
        codesign --force --deep --sign - "${APP_BUNDLE}"
    fi
fi

codesign -dr - "${APP_BUNDLE}" 2>&1 | sed 's/^/  [codesign] /' || true
touch "${APP_BUNDLE}"

# Automatically sync to /Applications/AGYSpark.app atomically so Spotlight / Dock / Finder always launch the latest build
INSTALL_TARGET="/Applications/${APP_NAME}.app"
if [[ "${AGYDESK_SKIP_APPLICATIONS_SYNC:-0}" != "1" && "${APP_BUNDLE}" != "${INSTALL_TARGET}" ]]; then
    if [[ -w "/Applications" ]]; then
        echo "Syncing ${APP_BUNDLE} -> ${INSTALL_TARGET}..."
        STAGE_TARGET="/Applications/.${APP_NAME}.app.staging.$$"
        rm -rf "${STAGE_TARGET}"
        cp -R "${APP_BUNDLE}" "${STAGE_TARGET}"
        rm -rf "${INSTALL_TARGET}"
        mv "${STAGE_TARGET}" "${INSTALL_TARGET}"
        touch "${INSTALL_TARGET}"
    else
        echo "Note: /Applications is not writable; skipping automatic sync."
    fi
fi

echo "Done! App bundle ready at: ${APP_BUNDLE}"
