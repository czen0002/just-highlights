#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

INPUT_PATH="${ROOT_DIR}/AppSupport/AppIconSource.png"
OUTPUT_PATH="${ROOT_DIR}/AppSupport/AppIcon.icns"
PREVIEW_PNG_PATH=""

usage() {
    cat >&2 <<'EOF'
Usage: scripts/generate-app-icon.sh [--input <path>] [--output <path>] [--preview-png <path>]
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --input)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "Error: --input requires a non-empty file path" >&2
                usage
                exit 1
            fi
            INPUT_PATH="$2"
            shift 2
            ;;
        --output)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "Error: --output requires a non-empty file path" >&2
                usage
                exit 1
            fi
            OUTPUT_PATH="$2"
            shift 2
            ;;
        --preview-png)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "Error: --preview-png requires a non-empty file path" >&2
                usage
                exit 1
            fi
            PREVIEW_PNG_PATH="$2"
            shift 2
            ;;
        *)
            echo "Error: unknown argument '$1'" >&2
            usage
            exit 1
            ;;
    esac
done

if [[ ! -f "${INPUT_PATH}" ]]; then
    echo "Error: input image not found at '${INPUT_PATH}'" >&2
    exit 1
fi

if [[ -z "${SDKROOT:-}" ]]; then
    DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
    if [[ "${DEV_DIR}" == "/Library/Developer/CommandLineTools" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
        export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    else
        DETECTED_SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"
        if [[ -n "${DETECTED_SDK}" ]]; then
            export SDKROOT="${DETECTED_SDK}"
        fi
    fi
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/justhighlights-app-icon.XXXXXX")"
trap 'rm -rf "${TMP_DIR}"' EXIT

ensure_writable_cache() {
    local var_name="$1"
    local fallback_dir="$2"
    local current_val="${!var_name:-}"

    if [[ -n "${current_val}" ]]; then
        if mkdir -p "${current_val}" 2>/dev/null; then
            local probe="${current_val}/.jh-write-probe-$$"
            if ( : > "${probe}" ) 2>/dev/null; then
                rm -f "${probe}"
                return 0
            fi
        fi
    else
        local darwin_cache
        darwin_cache="$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null || true)"
        if [[ -n "${darwin_cache}" && -d "${darwin_cache}" ]]; then
            local probe="${darwin_cache}/.jh-write-probe-$$"
            if ( : > "${probe}" ) 2>/dev/null; then
                rm -f "${probe}"
                return 0
            fi
        fi
    fi

    mkdir -p "${fallback_dir}"
    export "${var_name}=${fallback_dir}"
}

ensure_writable_cache CLANG_MODULE_CACHE_PATH "${TMP_DIR}/clang-module-cache"
ensure_writable_cache SWIFT_MODULECACHE_PATH "${TMP_DIR}/swift-module-cache"

ICONSET_DIR="${TMP_DIR}/AppIcon.iconset"
RENDER_SCRIPT="${TMP_DIR}/render_icon.swift"

cat > "${RENDER_SCRIPT}" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import QuartzCore

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Error: \(message)\n".utf8))
    exit(1)
}

func writePNG(_ image: CGImage, to url: URL) {
    let parent = url.deletingLastPathComponent()
    do {
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    } catch {
        fail("Could not create parent directory '\(parent.path)': \(error.localizedDescription)")
    }

    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        fail("Could not create PNG destination at '\(url.path)'")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fail("Could not write PNG image to '\(url.path)'")
    }
}

func makeSRGBContext(size: Int) -> CGContext {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
        fail("Could not create sRGB color space")
    }
    let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fail("Could not allocate \(size)x\(size) sRGB CGContext")
    }
    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    return context
}

func packIconsetToICNS(iconsetURL: URL, outputURL: URL) {
    let chunkSpecs: [(tag: String, filename: String)] = [
        ("icp4", "icon_16x16.png"),
        ("ic11", "icon_16x16@2x.png"),
        ("icp5", "icon_32x32.png"),
        ("ic12", "icon_32x32@2x.png"),
        ("ic07", "icon_128x128.png"),
        ("ic13", "icon_128x128@2x.png"),
        ("ic08", "icon_256x256.png"),
        ("ic14", "icon_256x256@2x.png"),
        ("ic09", "icon_512x512.png"),
        ("ic10", "icon_512x512@2x.png")
    ]

    var body = Data()
    for spec in chunkSpecs {
        let pngURL = iconsetURL.appendingPathComponent(spec.filename, isDirectory: false)
        guard let pngData = try? Data(contentsOf: pngURL) else {
            fail("Missing iconset PNG '\(pngURL.path)'")
        }
        let chunkLength = UInt32(8 + pngData.count).bigEndian
        body.append(contentsOf: spec.tag.utf8)
        withUnsafeBytes(of: chunkLength) { body.append(contentsOf: $0) }
        body.append(pngData)
    }

    var icnsData = Data(capacity: 8 + body.count)
    icnsData.append(contentsOf: "icns".utf8)
    let totalLength = UInt32(8 + body.count).bigEndian
    withUnsafeBytes(of: totalLength) { icnsData.append(contentsOf: $0) }
    icnsData.append(body)

    do {
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try icnsData.write(to: outputURL, options: .atomic)
    } catch {
        fail("Could not write ICNS file to '\(outputURL.path)': \(error.localizedDescription)")
    }
}

let args = CommandLine.arguments
if args.count == 4 && args[1] == "--pack-icns" {
    packIconsetToICNS(
        iconsetURL: URL(fileURLWithPath: args[2], isDirectory: true),
        outputURL: URL(fileURLWithPath: args[3], isDirectory: false)
    )
    exit(0)
}

guard args.count == 3 || args.count == 4 else {
    fail("Internal usage error: expected <input> <iconsetDir> [previewPng]")
}

let inputURL = URL(fileURLWithPath: args[1])
let iconsetURL = URL(fileURLWithPath: args[2], isDirectory: true)
let previewURL: URL? = args.count == 4 && !args[3].isEmpty ? URL(fileURLWithPath: args[3]) : nil

guard let imageSource = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
      let sourceImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
    fail("Could not decode image at '\(inputURL.path)'")
}

let sourceWidth = sourceImage.width
let sourceHeight = sourceImage.height
if sourceWidth != sourceHeight {
    fail("Input image must be square, got \(sourceWidth)x\(sourceHeight)")
}
if sourceWidth < 1024 {
    fail("Input image must be at least 1024x1024, got \(sourceWidth)x\(sourceHeight)")
}

let canvasSize = 1024
let squircleSize: CGFloat = 824
let squircleMargin: CGFloat = 100
let squircleCornerRadius: CGFloat = 185

let rootLayer = CALayer()
rootLayer.frame = CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize)
rootLayer.backgroundColor = nil
rootLayer.contentsScale = 1.0

let shadowContainer = CALayer()
shadowContainer.frame = CGRect(x: squircleMargin, y: squircleMargin, width: squircleSize, height: squircleSize)
shadowContainer.cornerRadius = squircleCornerRadius
shadowContainer.cornerCurve = .continuous
shadowContainer.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
shadowContainer.shadowColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
shadowContainer.shadowOpacity = 0.28
shadowContainer.shadowRadius = 12
shadowContainer.shadowOffset = CGSize(width: 0, height: -12)
shadowContainer.contentsScale = 1.0

let artworkLayer = CALayer()
artworkLayer.frame = CGRect(x: 0, y: 0, width: squircleSize, height: squircleSize)
artworkLayer.cornerRadius = squircleCornerRadius
artworkLayer.cornerCurve = .continuous
artworkLayer.masksToBounds = true
artworkLayer.contents = sourceImage
artworkLayer.contentsGravity = .resizeAspectFill
artworkLayer.minificationFilter = .trilinear
artworkLayer.contentsScale = 1.0

shadowContainer.addSublayer(artworkLayer)
rootLayer.addSublayer(shadowContainer)

let masterContext = makeSRGBContext(size: canvasSize)
rootLayer.render(in: masterContext)

guard let masterImage = masterContext.makeImage() else {
    fail("Failed to materialize rendered 1024x1024 master CGImage")
}

if let previewURL {
    writePNG(masterImage, to: previewURL)
}

do {
    try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
} catch {
    fail("Could not create iconset directory '\(iconsetURL.path)': \(error.localizedDescription)")
}

let iconsetEntries: [(filename: String, size: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for entry in iconsetEntries {
    let destinationURL = iconsetURL.appendingPathComponent(entry.filename, isDirectory: false)
    if entry.size == canvasSize {
        writePNG(masterImage, to: destinationURL)
    } else {
        let context = makeSRGBContext(size: entry.size)
        context.interpolationQuality = .high
        context.draw(masterImage, in: CGRect(x: 0, y: 0, width: entry.size, height: entry.size))
        guard let scaledImage = context.makeImage() else {
            fail("Failed to downsample icon to \(entry.size)x\(entry.size)")
        }
        writePNG(scaledImage, to: destinationURL)
    }
}
SWIFT

if [[ -n "${PREVIEW_PNG_PATH}" ]]; then
    /usr/bin/swift "${RENDER_SCRIPT}" "${INPUT_PATH}" "${ICONSET_DIR}" "${PREVIEW_PNG_PATH}"
else
    /usr/bin/swift "${RENDER_SCRIPT}" "${INPUT_PATH}" "${ICONSET_DIR}"
fi

STAGED_OUTPUT="${TMP_DIR}/AppIcon.icns"
ICONUTIL_ERR="${TMP_DIR}/iconutil.stderr"
if ! /usr/bin/iconutil -c icns "${ICONSET_DIR}" -o "${STAGED_OUTPUT}" 2>"${ICONUTIL_ERR}"; then
    # In LaunchServices-restricted sandboxes, iconutil cannot resolve the com.apple.iconset UTI
    # and reports "Invalid Iconset." even for a complete 10-file iconset. Fall back to packing
    # the same rendered PNGs directly into a standard Apple ICNS container.
    if grep -q "Invalid Iconset\." "${ICONUTIL_ERR}"; then
        echo "Warning: iconutil failed with 'Invalid Iconset.'; falling back to built-in ICNS packer." >&2
        /usr/bin/swift "${RENDER_SCRIPT}" --pack-icns "${ICONSET_DIR}" "${STAGED_OUTPUT}"
    else
        cat "${ICONUTIL_ERR}" >&2
        exit 1
    fi
fi

OUTPUT_DIR="$(dirname "${OUTPUT_PATH}")"
mkdir -p "${OUTPUT_DIR}"
mv -f "${STAGED_OUTPUT}" "${OUTPUT_PATH}"
