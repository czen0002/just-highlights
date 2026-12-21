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
LOCALIZATIONS_DIR="${ROOT_DIR}/AppSupport/Localizations"
APP_ICON_FILE="${ROOT_DIR}/AppSupport/AppIcon.icns"

PRINT_PLATFORM_VERSION=0
for arg in "$@"; do
    case "${arg}" in
        --print-platform-version)
            PRINT_PLATFORM_VERSION=1
            ;;
        *)
            echo "Error: unknown argument '${arg}'" >&2
            exit 1
            ;;
    esac
done

# Auto-detect CLT SwiftUI SDK when SDKROOT is unset on CommandLineTools-only machines.
if [[ -z "${SDKROOT:-}" ]]; then
    DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
    if [[ "${DEV_DIR}" == "/Library/Developer/CommandLineTools" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
        export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    fi
fi

if [[ ! -f "${INFO_PLIST}" ]]; then
    echo "Error: Info.plist not found at ${INFO_PLIST}" >&2
    exit 1
fi

normalize_macho_version() {
    local v="$1"
    if [[ "${v}" =~ ^[0-9]+$ ]]; then
        printf '%s.0\n' "${v}"
    elif [[ "${v}" =~ ^([0-9]+\.[0-9]+)\.0$ ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
    else
        printf '%s\n' "${v}"
    fi
}

RAW_MIN_MACOS_VERSION="$(plutil -extract LSMinimumSystemVersion raw "${INFO_PLIST}" 2>/dev/null || true)"
MIN_MACOS_VERSION="$(normalize_macho_version "${RAW_MIN_MACOS_VERSION:-14.0}")"

RAW_SDK_VERSION=""
if [[ -n "${SDKROOT:-}" ]]; then
    if [[ -f "${SDKROOT}/SDKSettings.json" ]]; then
        RAW_SDK_VERSION="$(plutil -extract Version raw "${SDKROOT}/SDKSettings.json" 2>/dev/null || true)"
    elif [[ -f "${SDKROOT}/SDKSettings.plist" ]]; then
        RAW_SDK_VERSION="$(plutil -extract Version raw "${SDKROOT}/SDKSettings.plist" 2>/dev/null || true)"
    fi
fi
if [[ -z "${RAW_SDK_VERSION}" ]]; then
    RAW_SDK_VERSION="$(xcrun --show-sdk-version 2>/dev/null || true)"
fi

SDK_VERSION=""
if [[ -n "${RAW_SDK_VERSION}" ]]; then
    SDK_VERSION="$(normalize_macho_version "${RAW_SDK_VERSION}")"
fi

if [[ "${PRINT_PLATFORM_VERSION}" -eq 1 ]]; then
    echo "minos=${MIN_MACOS_VERSION} sdk=${SDK_VERSION}"
    exit 0
fi

if [[ ! -d "${LOCALIZATIONS_DIR}" ]]; then
    echo "Error: Localizations directory not found at ${LOCALIZATIONS_DIR}" >&2
    exit 1
fi

if [[ ! -f "${APP_ICON_FILE}" ]]; then
    echo "Error: AppIcon.icns not found at ${APP_ICON_FILE}" >&2
    exit 1
fi

# Allow callers to pass extra SwiftPM flags (e.g. sandbox/offline cache flags) via SWIFT_BUILD_ARGS.
SWIFT_ARGS=(-c "${BUILD_CONFIG}")
if [[ -n "${SDK_VERSION}" ]]; then
    # SwiftPM's swiftbuild otherwise links macOS targets with sdk == minos (e.g. 14.0),
    # which triggers AppKit legacy compatibility chrome regressions on newer macOS releases.
    SWIFT_ARGS+=(
        -Xlinker -platform_version
        -Xlinker macos
        -Xlinker "${MIN_MACOS_VERSION}"
        -Xlinker "${SDK_VERSION}"
    )
fi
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

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${EXECUTABLE_PATH}" "${MACOS_DIR}/${EXECUTABLE_NAME}"
cp "${INFO_PLIST}" "${CONTENTS_DIR}/Info.plist"
cp "${APP_ICON_FILE}" "${RESOURCES_DIR}/AppIcon.icns"

if [[ -n "${SDK_VERSION}" ]]; then
    EMBEDDED_BUILD_VERSION="$(
        otool -l "${MACOS_DIR}/${EXECUTABLE_NAME}" | awk '
            /cmd LC_BUILD_VERSION/ { in_block = 1; next }
            in_block && /^[[:space:]]*(minos|sdk)[[:space:]]+/ { print $1 "=" $2 }
            in_block && /ntools/ { in_block = 0 }
        '
    )"
    EMBEDDED_MINOS="$(printf '%s\n' "${EMBEDDED_BUILD_VERSION}" | awk -F= '$1 == "minos" { print $2; exit }')"
    EMBEDDED_SDK="$(printf '%s\n' "${EMBEDDED_BUILD_VERSION}" | awk -F= '$1 == "sdk" { print $2; exit }')"
    if [[ "${EMBEDDED_MINOS}" != "${MIN_MACOS_VERSION}" || "${EMBEDDED_SDK}" != "${SDK_VERSION}" ]]; then
        echo "Error: expected LC_BUILD_VERSION minos=${MIN_MACOS_VERSION} sdk=${SDK_VERSION}, got minos=${EMBEDDED_MINOS:-<none>} sdk=${EMBEDDED_SDK:-<none>}" >&2
        exit 1
    fi
fi

# Copy SwiftPM resource bundles (e.g. JustHighlights_AppLocalization.bundle, KeyboardShortcuts_KeyboardShortcuts.bundle, GRDB_GRDB.bundle)
# so Bundle.module resolves inside Contents/Resources when launching the bundled .app.
shopt -s nullglob
BUNDLES=("${BIN_DIR}"/*.bundle)
LPROJ_DIRS=("${LOCALIZATIONS_DIR}"/*.lproj)
shopt -u nullglob
for bundle in "${BUNDLES[@]}"; do
    cp -R "${bundle}" "${RESOURCES_DIR}/"
done

if [[ "${#LPROJ_DIRS[@]}" -eq 0 ]]; then
    echo "Error: no .lproj directories found in ${LOCALIZATIONS_DIR}" >&2
    exit 1
fi
for lproj in "${LPROJ_DIRS[@]}"; do
    cp -R "${lproj}" "${RESOURCES_DIR}/"
done

# Verify required localization, UI font, and app icon assets were bundled before signing.
if [[ ! -d "${RESOURCES_DIR}/JustHighlights_AppLocalization.bundle" ]]; then
    echo "Error: required SwiftPM resource bundle missing at ${RESOURCES_DIR}/JustHighlights_AppLocalization.bundle" >&2
    exit 1
fi
UI_RESOURCE_BUNDLE="${RESOURCES_DIR}/JustHighlights_JustHighlightsUI.bundle"
if [[ ! -d "${UI_RESOURCE_BUNDLE}" ]]; then
    echo "Error: required SwiftPM UI resource bundle missing at ${UI_RESOURCE_BUNDLE}" >&2
    exit 1
fi
for font_file in \
    Newsreader-Variable.ttf \
    Newsreader-Italic-Variable.ttf \
    ProzaLibre-Regular.ttf \
    ProzaLibre-Medium.ttf \
    ProzaLibre-SemiBold.ttf \
    ProzaLibre-Italic.ttf \
    RedHatMono-Variable.ttf; do
    if [[ ! -f "${UI_RESOURCE_BUNDLE}/Contents/Resources/${font_file}" && ! -f "${UI_RESOURCE_BUNDLE}/Contents/Resources/Fonts/${font_file}" ]]; then
        echo "Error: required bundled font missing from ${UI_RESOURCE_BUNDLE}: ${font_file}" >&2
        exit 1
    fi
done
for locale in en zh-Hans zh-Hant; do
    if [[ ! -f "${RESOURCES_DIR}/${locale}.lproj/InfoPlist.strings" ]]; then
        echo "Error: required InfoPlist.strings missing at ${RESOURCES_DIR}/${locale}.lproj/InfoPlist.strings" >&2
        exit 1
    fi
done
if [[ ! -f "${RESOURCES_DIR}/AppIcon.icns" ]]; then
    echo "Error: required AppIcon.icns missing at ${RESOURCES_DIR}/AppIcon.icns" >&2
    exit 1
fi

echo "==> Signing ${APP_BUNDLE} with identity '${CODESIGN_IDENTITY}'..."
codesign --force --deep --sign "${CODESIGN_IDENTITY}" "${APP_BUNDLE}"

echo "==> Bundle ready: ${APP_BUNDLE}"
echo "open build/JustHighlights.app"
