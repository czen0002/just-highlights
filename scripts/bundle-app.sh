#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

BUILD_CONFIG="${BUILD_CONFIG:-debug}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
APP_NAME="JustHighlights"
EXECUTABLE_NAME="JustHighlightsApp"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
INFO_PLIST="${ROOT_DIR}/AppSupport/Info.plist"

# Auto-detect CLT SwiftUI SDK when SDKROOT is unset on CommandLineTools-only machines.
if [[ -z "${SDKROOT:-}" ]]; then
    DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
    if [[ "${DEV_DIR}" == "/Library/Developer/CommandLineTools" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
        export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    fi
fi

# Allow callers to pass extra SwiftPM flags (e.g. sandbox/offline cache flags) via SWIFT_BUILD_ARGS.
SWIFT_ARGS=(-c "${BUILD_CONFIG}")
if [[ -n "${SWIFT_BUILD_ARGS:-}" ]]; then
    # shellcheck disable=SC2206
    EXTRA_ARGS=(${SWIFT_BUILD_ARGS})
    SWIFT_ARGS+=("${EXTRA_ARGS[@]}")
fi

echo "==> Building ${EXECUTABLE_NAME} (${BUILD_CONFIG})..."
swift build "${SWIFT_ARGS[@]}" --product "${EXECUTABLE_NAME}"

BIN_DIR="$(swift build "${SWIFT_ARGS[@]}" --show-bin-path)"
EXECUTABLE_PATH="${BIN_DIR}/${EXECUTABLE_NAME}"

if [[ ! -x "${EXECUTABLE_PATH}" ]]; then
    echo "Error: built executable not found at ${EXECUTABLE_PATH}" >&2
    exit 1
fi

if [[ ! -f "${INFO_PLIST}" ]]; then
    echo "Error: Info.plist not found at ${INFO_PLIST}" >&2
    exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${EXECUTABLE_PATH}" "${MACOS_DIR}/${EXECUTABLE_NAME}"
cp "${INFO_PLIST}" "${CONTENTS_DIR}/Info.plist"

# Copy SwiftPM resource bundles (e.g. KeyboardShortcuts_KeyboardShortcuts.bundle, GRDB_GRDB.bundle)
# so Bundle.module resolves inside Contents/Resources when launching the bundled .app.
shopt -s nullglob
BUNDLES=("${BIN_DIR}"/*.bundle)
shopt -u nullglob
for bundle in "${BUNDLES[@]}"; do
    cp -R "${bundle}" "${RESOURCES_DIR}/"
done

echo "==> Signing ${APP_BUNDLE} with identity '${CODESIGN_IDENTITY}'..."
codesign --force --deep --sign "${CODESIGN_IDENTITY}" "${APP_BUNDLE}"

echo "==> Bundle ready: ${APP_BUNDLE}"
echo "open build/JustHighlights.app"
