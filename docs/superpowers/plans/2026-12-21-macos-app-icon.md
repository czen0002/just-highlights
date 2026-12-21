# JustHighlights macOS App Icon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Per `.agents/rules/rules.md`, tasks MUST run strictly serially (Task 1 → Task 2) in an isolated git worktree with fresh Implementer (`inherit`) + Task Reviewer (`inherit`) per task, pausing for user confirmation after each task, followed by a Final Global Reviewer before branch integration.

**Goal:** Add a single Light-mode macOS App Bundle Icon (`AppIcon.icns`) pre-generated without Xcode from the `1024 × 1024` full-bleed Light master PNG and wire it into `AppSupport/Info.plist`, `scripts/bundle-app.sh`, and automated packaging tests.

**Architecture:** A reproducible CLT-only Bash + Swift (`CoreGraphics`/`QuartzCore`/`ImageIO`) script (`scripts/generate-app-icon.sh`) renders `AppSupport/AppIconSource.png` onto a `1024 × 1024` transparent sRGB canvas using an Apple HIG continuous squircle (`824 × 824` centered, `100 px` margin, `185 px` continuous corner radius, subtle downward drop shadow), downsamples all 10 required `.iconset` slots, and packs `AppSupport/AppIcon.icns` via `/usr/bin/iconutil`. `AppSupport/Info.plist` declares `CFBundleIconFile = AppIcon`, and `scripts/bundle-app.sh` copies and verifies `AppIcon.icns` inside `Contents/Resources/` before code signing.

**Tech Stack:** Bash, Swift CLI (`CoreGraphics`, `QuartzCore`, `ImageIO`, `UniformTypeIdentifiers`), `/usr/bin/iconutil`, Swift Testing (`Testing` framework), SwiftPM (`swift test -Xswiftc -strict-concurrency=complete`).

**Spec:** `docs/superpowers/specs/2026-12-21-macos-app-icon-design.md`

## Global Constraints

- Single Light-mode static `AppIcon.icns` only; no Dark/Tinted `Assets.car`, no `actool`/Xcode dependency, no runtime `NSApp.applicationIconImage` switching.
- Do not commit unused dark-mode master artwork into the repository.
- Do not modify `MenuBarExtra` (`highlighter` SF Symbol), `OnboardingView`, `SettingsView`, or bundle version numbers (`CFBundleShortVersionString` / `CFBundleVersion`).
- Zero third-party CLI or Python dependencies; `scripts/generate-app-icon.sh` must run with standard macOS Command Line Tools (`/usr/bin/swift`, `/usr/bin/iconutil`, `xcrun`).
- Rendered `1024 × 1024` icon master must be sRGB RGBA PNG with `824 × 824` centered continuous squircle (`100 px` margins, `185 px` continuous corner radius) and downward macOS HIG drop shadow (`offset (0, -12)` in CoreGraphics bottom-left coords, `CALayer.shadowRadius = 12` / CoreGraphics `blur = 24`, black `28%` opacity) completely inside the `100 px` transparent margin.
- Pre-generated `AppSupport/AppIcon.icns` is committed; `scripts/bundle-app.sh` copies and verifies it without re-running icon generation.
- Develop strictly inside an isolated worktree (`.worktrees/macos-app-icon`, branch `feat/macos-app-icon`); never commit implementation changes directly to `main`.

## Review Focus

1. **Opaque background / missing alpha regression:** `AppSupport/AppIcon.icns` could accidentally pack opaque corners if the CoreGraphics bitmap lacks alpha or omits squircle clipping — pinned by Task 1 decoding `AppIcon.icns` `1024 × 1024` image and asserting all 4 corners have `alpha == 0` while the center pixel has `alpha == 255`.
2. **Inverted Y-axis drop shadow or edge truncation:** CoreGraphics uses bottom-left origin; an inverted Y offset places the shadow above the squircle, or excessive blur clips at canvas edge — pinned by Task 1 checking the `--preview-png` outer 1 px border has `alpha == 0` on all 4 edges AND that translucent shadow pixels (`0 < alpha < 255`) appear immediately below the squircle (`y` in `925...955`, `x = 512`) rather than above (`y` in `45...75`, `x = 512`, where alpha is `0` or strictly less than below).
3. **Invalid source dimensions (undersized or non-square):** Future icon updates could accidentally pass a `< 1024 px` or non-square PNG — pinned by Task 1 invoking `scripts/generate-app-icon.sh` with a generated `512 × 512` PNG and a `1200 × 1024` PNG and asserting non-zero exit code and no output file created.
4. **Paths containing spaces & unknown CLI flags:** Unquoted shell variables break on spaces in paths, and silent flag ignorance hides typos — pinned by Task 1 passing an `--output` and `--preview-png` path containing spaces (`"out dir/AppIcon.icns"`) and asserting exit 0 + valid files, plus passing `--unknown-flag` and missing `--input` and asserting non-zero exit code.
5. **Missing or unverified `AppIcon.icns` in bundle packaging:** `bundle-app.sh` could silently build an icon-less `.app` if `AppSupport/AppIcon.icns` is deleted or copy is skipped — pinned by Task 2 asserting `AppSupport/Info.plist` `CFBundleIconFile == "AppIcon"`, `scripts/bundle-app.sh` contains both source existence check and `${RESOURCES_DIR}/AppIcon.icns` post-copy verification, and end-to-end `./scripts/bundle-app.sh` + `codesign --verify --deep --strict`.

---

## File Structure

- **Create `AppSupport/AppIconSource.png`**: Exact copy of `/Users/czen/Downloads/stitch_just_highlights_home_screen_redesign 2/just_highlights_app_logo_full_bleed_1024px_master/screen.png` (`1024 × 1024` PNG, RGB).
- **Create `scripts/generate-app-icon.sh`**: Executable Bash script embedding a self-contained Swift renderer (`CoreGraphics` + `QuartzCore` + `ImageIO` + `UniformTypeIdentifiers`) and `/usr/bin/iconutil -c icns` packer.
- **Create `AppSupport/AppIcon.icns`**: Pre-generated 10-slot macOS icon file produced by running `./scripts/generate-app-icon.sh`.
- **Modify `AppSupport/Info.plist`**: Add `CFBundleIconFile` = `AppIcon`.
- **Modify `scripts/bundle-app.sh`**: Validate `AppSupport/AppIcon.icns`, copy into `Contents/Resources/AppIcon.icns`, and verify before `codesign`.
- **Create `Tests/AppLocalizationTests/AppIconPackagingTests.swift`**: Swift Testing suite verifying source asset, generator CLI & geometry, pre-generated `.icns`, `Info.plist`, and `bundle-app.sh`.

---

### Task 1: Icon Source Asset, CLT Generator Script, and Pre-generated `AppIcon.icns`

**Files:**
- Create: `AppSupport/AppIconSource.png`
- Create: `scripts/generate-app-icon.sh`
- Create: `AppSupport/AppIcon.icns`
- Test: `Tests/AppLocalizationTests/AppIconPackagingTests.swift`

**Interfaces:**
- Consumes: External master PNG `/Users/czen/Downloads/stitch_just_highlights_home_screen_redesign 2/just_highlights_app_logo_full_bleed_1024px_master/screen.png` (copied to `AppSupport/AppIconSource.png`).
- Produces:
  - `AppSupport/AppIconSource.png` (`1024 × 1024` PNG)
  - `AppSupport/AppIcon.icns` (valid Apple `icns` with all 10 standard `.iconset` resolutions up to `1024 × 1024` RGBA)
  - `scripts/generate-app-icon.sh [--input <path>] [--output <path>] [--preview-png <path>]` (exit 0 on success; non-zero on missing/invalid/non-square/undersized input or unknown flags)

- [ ] **Step 1: Write failing tests for icon source, generator script, and pre-generated `.icns`**

Create `Tests/AppLocalizationTests/AppIconPackagingTests.swift` with `@Suite("App Icon Packaging")` and the following Swift Testing tests (using `Foundation`, `Testing`, `ImageIO`, `CoreGraphics`):
  - `appIconSourcePNGExistsAndIs1024Square()`: asserts `AppSupport/AppIconSource.png` exists, decodes via `CGImageSource`, `type == "public.png"`, `width == 1024`, `height == 1024`.
  - `pregeneratedAppIconICNSIsValidMultiResolutionWithTransparentMargins()`: asserts `AppSupport/AppIcon.icns` exists, first 4 bytes equal ASCII `"icns"`, `CGImageSourceGetCount >= 6`, includes a `1024 × 1024` representation whose RGBA pixel buffer has `alpha == 0` at all 4 corners `(0,0)`, `(1023,0)`, `(0,1023)`, `(1023,1023)` and `alpha == 255` at center `(512,512)`.
  - `generateAppIconScriptProducesValidICNSAndPreviewWithDownwardShadow()`: asserts `scripts/generate-app-icon.sh` exists and is executable; runs it into a temp directory containing a space (`"icon out/AppIcon.icns"` and `"icon out/preview.png"`) with `--input AppSupport/AppIconSource.png`; asserts exit status `0`, valid `icns` output, `1024 × 1024` preview PNG with:
    - outermost 1 px border transparent (`alpha == 0` at `(0,0)`, `(512,0)`, `(1023,0)`, `(0,512)`, `(1023,512)`, `(0,1023)`, `(512,1023)`, `(1023,1023)`);
    - center `(512,512)` opaque (`alpha == 255`);
    - downward shadow present below squircle (at least one pixel at `x = 512, y` in `925...955` has `alpha > 0 && alpha < 255`) and stronger than symmetric top margin (`maxAlpha` in `y: 925...955` > `maxAlpha` in `y: 68...98` at `x = 512`).
  - `generateAppIconScriptRejectsInvalidInputsAndFlags()`: runs `scripts/generate-app-icon.sh` against (a) `--unknown-flag`, (b) missing input file, (c) generated temp `512 × 512` PNG, and (d) generated temp `1200 × 1024` PNG; asserts non-zero exit code for each and that no output `.icns` file is created.

- [ ] **Step 2: Run the new test suite to confirm RED**

Run (in worktree):
```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk CLANG_MODULE_CACHE_PATH=/tmp/jh-clang-cache SWIFT_MODULECACHE_PATH=/tmp/jh-swift-cache swift test --disable-sandbox --cache-path /tmp/jh-spm-cache --config-path /tmp/jh-spm-config --security-path /tmp/jh-spm-security --filter AppIconPackagingTests
```
Expected: FAIL because `AppSupport/AppIconSource.png`, `scripts/generate-app-icon.sh`, and `AppSupport/AppIcon.icns` do not exist yet.

- [ ] **Step 3: Copy `AppSupport/AppIconSource.png`**

Copy `/Users/czen/Downloads/stitch_just_highlights_home_screen_redesign 2/just_highlights_app_logo_full_bleed_1024px_master/screen.png` to `AppSupport/AppIconSource.png` (without modifying pixel bytes). Verify `sips -g pixelWidth -g pixelHeight -g format AppSupport/AppIconSource.png` reports `1024 × 1024` `png`.

- [ ] **Step 4: Implement `scripts/generate-app-icon.sh`**

Create executable Bash script `scripts/generate-app-icon.sh` (`chmod +x`):
  - Parses `--input <path>`, `--output <path>`, `--preview-png <path>`, failing with clear stderr message on missing flag values or unknown arguments.
  - Defaults `--input` to `${ROOT_DIR}/AppSupport/AppIconSource.png` and `--output` to `${ROOT_DIR}/AppSupport/AppIcon.icns`.
  - Sets `SDKROOT` via `xcrun --show-sdk-path` if unset; ensures writable `CLANG_MODULE_CACHE_PATH` / `SWIFT_MODULECACHE_PATH` fallback in temp dir when default module cache isn't writable (so tests work cleanly inside sandboxed environments too).
  - Creates a temporary workspace (`mktemp -d`) with `trap 'rm -rf "${TMP_DIR}"' EXIT`.
  - Runs an embedded Swift script (`swift "${TMP_DIR}/render_icon.swift" ...`) that:
    1. Loads input via `CGImageSource`, rejects undecodable, non-square (`width != height`), or undersized (`width < 1024`) images with exit 1.
    2. Renders a `1024 × 1024` sRGB premultiplied RGBA `CGContext` with transparent background:
       - Constructs a `CALayer` hierarchy (or native `CALayer` continuous squircle mask):
         - Root layer `1024 × 1024`, transparent background.
         - Shadow container `CALayer` with `frame = CGRect(x: 100, y: 100, width: 824, height: 824)`, `cornerRadius = 185`, `cornerCurve = .continuous`, `backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)` (only behind clipped artwork so shadow casts from exact continuous squircle shape), `shadowColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)`, `shadowOpacity = 0.28`, `shadowRadius = 12`, `shadowOffset = CGSize(width: 0, height: -12)`.
         - Child artwork `CALayer` with `frame = CGRect(x: 0, y: 0, width: 824, height: 824)`, `cornerRadius = 185`, `cornerCurve = .continuous`, `masksToBounds = true`, `contents = sourceImage`, `contentsGravity = .resizeAspectFill`, `minificationFilter = .trilinear`.
       - Renders into the `1024 × 1024` sRGB `CGContext` (verify Y-axis orientation so artwork is right-side-up and shadow falls visually downward below the squircle!).
    3. Writes optional `--preview-png` (creating parent directory if needed) and writes all 10 Apple `.iconset` PNG files (`16`, `32`, `32`, `64`, `128`, `256`, `256`, `512`, `512`, `1024`) downsampled from the rendered `1024 × 1024` master using `CGInterpolationQuality.high`.
  - Runs `/usr/bin/iconutil -c icns "${TMP_DIR}/AppIcon.iconset" -o "${OUTPUT_PATH}"` (creating parent directory of `${OUTPUT_PATH}` if needed).

- [ ] **Step 5: Generate `AppSupport/AppIcon.icns` and visually inspect the rendered `1024 × 1024` preview**

Run `./scripts/generate-app-icon.sh --preview-png /tmp/justhighlights-icon-preview.png` and inspect `/tmp/justhighlights-icon-preview.png` (confirm right-side-up document & nib, Apple continuous squircle silhouette, `100 px` margins, subtle downward shadow, no artifacts), then delete `/tmp/justhighlights-icon-preview.png`.

- [ ] **Step 6: Run tests to verify GREEN**

Run `AppIconPackagingTests` and full `swift test -Xswiftc -strict-concurrency=complete`.
Expected: All `AppIconPackagingTests` PASS and full suite PASS with zero new warnings.

- [ ] **Step 7: Commit Task 1**

```bash
git add AppSupport/AppIconSource.png AppSupport/AppIcon.icns scripts/generate-app-icon.sh Tests/AppLocalizationTests/AppIconPackagingTests.swift
git commit -m "feat(app): add CLT macOS app icon generator and pre-generated AppIcon.icns"
```

---

### Task 2: Wire `AppIcon.icns` into `Info.plist`, `scripts/bundle-app.sh`, and Bundle Verification

**Files:**
- Modify: `AppSupport/Info.plist:1-38`
- Modify: `scripts/bundle-app.sh:1-189`
- Test: `Tests/AppLocalizationTests/AppIconPackagingTests.swift`

**Interfaces:**
- Consumes: `AppSupport/AppIcon.icns` produced by Task 1.
- Produces:
  - `AppSupport/Info.plist` containing `<key>CFBundleIconFile</key><string>AppIcon</string>`
  - `scripts/bundle-app.sh` copying `AppSupport/AppIcon.icns` → `build/JustHighlights.app/Contents/Resources/AppIcon.icns` with pre-build and pre-codesign existence checks

- [ ] **Step 1: Add failing packaging tests for `Info.plist` and `scripts/bundle-app.sh`**

Append two tests to `AppIconPackagingTests` in `Tests/AppLocalizationTests/AppIconPackagingTests.swift`:
  - `infoPlistDeclaresAppIconFile()`: loads `AppSupport/Info.plist` via `PropertyListSerialization` and asserts `plist["CFBundleIconFile"] as? String == "AppIcon"`.
  - `bundleScriptCopiesAndValidatesAppIconICNS()`: reads `scripts/bundle-app.sh` and asserts it references `AppSupport/AppIcon.icns`, copies it to `${RESOURCES_DIR}/AppIcon.icns`, and verifies `${RESOURCES_DIR}/AppIcon.icns` before signing.

- [ ] **Step 2: Run `AppIconPackagingTests` to confirm RED**

Run filtered `AppIconPackagingTests`.
Expected: The 2 newly added tests FAIL while Task 1's 4 tests PASS.

- [ ] **Step 3: Update `AppSupport/Info.plist` and `scripts/bundle-app.sh`**

- In `AppSupport/Info.plist`, add:
  ```xml
      <key>CFBundleIconFile</key>
      <string>AppIcon</string>
  ```
  (in alphabetical order between `CFBundleExecutable` and `CFBundleIdentifier`).
- In `scripts/bundle-app.sh`:
  - Add `APP_ICON_FILE="${ROOT_DIR}/AppSupport/AppIcon.icns"` next to `INFO_PLIST` and `LOCALIZATIONS_DIR`.
  - Validate `if [[ ! -f "${APP_ICON_FILE}" ]]; then echo "Error: AppIcon.icns not found at ${APP_ICON_FILE}" >&2; exit 1; fi` alongside the `INFO_PLIST` / `LOCALIZATIONS_DIR` checks.
  - Copy `cp "${APP_ICON_FILE}" "${RESOURCES_DIR}/AppIcon.icns"` in the assembly section alongside `Info.plist`.
  - Add pre-signing check `if [[ ! -f "${RESOURCES_DIR}/AppIcon.icns" ]]; then echo "Error: required AppIcon.icns missing at ${RESOURCES_DIR}/AppIcon.icns" >&2; exit 1; fi`.

- [ ] **Step 4: Run full test suite, `plutil -lint`, `./scripts/bundle-app.sh`, and `codesign --verify`**

Run:
1. Full `swift test -Xswiftc -strict-concurrency=complete` — Expected: 100% PASS (293+ tests, 0 failures, 0 new warnings).
2. `plutil -lint AppSupport/Info.plist` — Expected: `AppSupport/Info.plist: OK`.
3. `./scripts/bundle-app.sh` — Expected: exits 0, `build/JustHighlights.app/Contents/Resources/AppIcon.icns` exists, `plutil -extract CFBundleIconFile raw build/JustHighlights.app/Contents/Info.plist` prints `AppIcon`.
4. `codesign --verify --deep --strict build/JustHighlights.app` — Expected: exits 0.

- [ ] **Step 5: Commit Task 2**

```bash
git add AppSupport/Info.plist scripts/bundle-app.sh Tests/AppLocalizationTests/AppIconPackagingTests.swift
git commit -m "feat(app): wire AppIcon.icns into Info.plist and bundle-app.sh"
```
