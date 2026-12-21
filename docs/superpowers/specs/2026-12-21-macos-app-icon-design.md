# JustHighlights macOS 应用图标接入设计规格

- **日期**：2026-12-21
- **状态**：待评审
- **目标范围**：基于用户提供的 `1024 × 1024` 明亮版满幅原稿，采用纯 Command Line Tools（无需 Xcode）可复现脚本预生成标准 macOS `AppIcon.icns` 并提交入库；完成 `AppSupport/Info.plist` 与 `scripts/bundle-app.sh` 接入及自动化打包测试，使应用在 Finder、Dock、Spotlight、`Cmd+Tab` 与关于窗口统一显示品牌图标。

---

## 1. 背景与目标

当前 `JustHighlights.app` 尚未配置应用图标（`AppSupport/Info.plist` 中无 `CFBundleIconFile`，`Contents/Resources/` 中无 `AppIcon.icns`），在 Finder、Dock 与应用切换器中仅显示 macOS 默认通用占位图标。

用户已确认采用明亮版满幅原稿（`1024 × 1024` PNG），在浅色与深色系统模式下统一使用该明亮版图标，且保持零 Xcode 依赖与预生成提交方式。

### 核心目标

- **接入单一标准 macOS 应用图标**：生成符合 Apple macOS HIG 视觉网格与全档位分辨率要求的 `AppSupport/AppIcon.icns`，打包进入 `JustHighlights.app/Contents/Resources/AppIcon.icns`。
- **零 Xcode 与零第三方依赖**：图标生成脚本仅依赖 macOS 自带的 Swift / CoreGraphics / AppKit 与 `/usr/bin/iconutil`，在纯 Command Line Tools 环境下可随时复现。
- **预生成提交，构建零额外开销**：将源图 `AppSupport/AppIconSource.png`、生成脚本 `scripts/generate-app-icon.sh` 与生成产物 `AppSupport/AppIcon.icns` 一并提交到仓库；`scripts/bundle-app.sh` 打包时直接复制并校验 `AppIcon.icns`，不重复执行图标渲染。
- **完整的自动化校验**：补充针对 `Info.plist`、源图规格、`.icns` 结构与透明通道、`bundle-app.sh` 打包校验以及生成脚本端到端行为的测试。

---

## 2. 非目标

- 不引入暗黑版双图标切换、运行时动态修改 `NSApp.applicationIconImage` 或 Xcode `actool` / `Assets.car` 流程。
- 不将未使用的暗黑版原稿提交到仓库（遵循 YAGNI）。
- 不修改菜单栏状态图标（`MenuBarExtra` 保持单色模板 SF Symbol `highlighter`）。
- 不修改应用内部 UI（例如 `OnboardingView` 左上角徽章、`SettingsView` 或其他视图保持不变）。
- 不修改版本号（`CFBundleShortVersionString` / `CFBundleVersion`）。

---

## 3. 详细设计

### 3.1 文件布局

| 路径 | 职责 |
| :--- | :--- |
| `AppSupport/AppIconSource.png` | 明亮版满幅 `1024 × 1024` PNG 源图（唯一源素材） |
| `AppSupport/AppIcon.icns` | 预生成的标准 10 档分辨率 macOS `.icns` 图标文件 |
| `scripts/generate-app-icon.sh` | 纯 CLT 可复现图标生成脚本（输入满幅 PNG，输出 `.icns` 与可选预览 PNG） |
| `AppSupport/Info.plist` | 新增 `CFBundleIconFile = AppIcon` 声明 |
| `scripts/bundle-app.sh` | 打包前检查、复制并签名前校验 `AppIcon.icns` |
| `Tests/AppLocalizationTests/AppIconPackagingTests.swift` | 应用图标元数据、资源规格、打包脚本与生成脚本自动化测试 |

### 3.2 图标渲染与 `.iconset` 规范（`scripts/generate-app-icon.sh`）

#### 命令行接口
- 默认运行 `./scripts/generate-app-icon.sh`：
  - `--input` 默认 `AppSupport/AppIconSource.png`
  - `--output` 默认 `AppSupport/AppIcon.icns`
- 可选参数：
  - `--input <path>`：指定源图路径
  - `--output <path>`：指定输出 `.icns` 路径
  - `--preview-png <path>`：额外输出渲染后的 `1024 × 1024` 透明底 PNG，便于人工与自动化视觉检查
- 遇到未知参数、源图不存在、非有效图像、非正方形或宽高小于 `1024 × 1024` 时，打印清晰错误到 stderr 并以非零状态退出。
- 临时 `.iconset` 目录通过 `mktemp -d` 创建并由 `trap` 保证无论成功或失败均自动清理；不残留中间目录。

#### 视觉与几何规范（Apple macOS HIG 标准）
1. **画布**：`1024 × 1024 px`，`sRGB` 色彩空间，32-bit RGBA（带 Alpha 透明背景）。
2. **图标主体**：将满幅源图以高质量插值绘制到居中 `824 × 824 px` 区域（左上/右下四周各留精确 `100 px` 透明安全边距）。
3. **圆角轮廓**：采用 Apple 连续圆角矩形（Continuous Squircle，半径 `185 px`，约为主体宽度的 `22.45%`），通过 macOS 原生连续圆角曲线裁切，使四条直边与转角过渡与系统原生 App 图标一致。
4. **外投影**：在 `100 px` 透明安全边距内为圆角主体施加轻微 macOS HIG 向下投影（水平偏移 `0`、向下偏移 `12 px`、模糊半径 `CALayer.shadowRadius = 12` / 等效 CoreGraphics `blur = 24 px`、黑色 `28%` 不透明度），确保柔和自然且不被画布边缘截断。
5. **10 档标准 `.iconset` 下采样**：从渲染完成的 `1024 × 1024` 透明底主图使用高质量插值（`CGInterpolationQuality.high`）生成全部 10 个 Apple 标准槽位，再由 `/usr/bin/iconutil -c icns` 打包：
   - `icon_16x16.png`（`16 × 16`）
   - `icon_16x16@2x.png`（`32 × 32`）
   - `icon_32x32.png`（`32 × 32`）
   - `icon_32x32@2x.png`（`64 × 64`）
   - `icon_128x128.png`（`128 × 128`）
   - `icon_128x128@2x.png`（`256 × 256`）
   - `icon_256x256.png`（`256 × 256`）
   - `icon_256x256@2x.png`（`512 × 512`）
   - `icon_512x512.png`（`512 × 512`）
   - `icon_512x512@2x.png`（`1024 × 1024`）

#### CLT 环境兼容性
- 与 `scripts/bundle-app.sh` 保持一致：当 `SDKROOT` 未设置且 `xcode-select -p` 为 `/Library/Developer/CommandLineTools` 时，自动探测已安装的 CLT `MacOSX*.sdk`（优先 `MacOSX26.5.sdk`，否则回退 `xcrun --show-sdk-path`），避免纯 CLT 环境下 `swift` 解释执行脚本找不到系统框架。

### 3.3 `Info.plist` 与打包脚本接入

#### `AppSupport/Info.plist`
新增键值：
```xml
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
```

#### `scripts/bundle-app.sh`
1. 定义 `APP_ICON_FILE="${ROOT_DIR}/AppSupport/AppIcon.icns"`。
2. 在构建与组装前校验 `[[ -f "${APP_ICON_FILE}" ]]`，缺失时输出明确错误并退出。
3. 在组装 `.app` 阶段执行 `cp "${APP_ICON_FILE}" "${RESOURCES_DIR}/AppIcon.icns"`。
4. 在签名前的资源校验阶段增加 `[[ -f "${RESOURCES_DIR}/AppIcon.icns" ]]` 检查，确保图标未落位时不会产出缺图标的签名包。

---

## 4. 测试与验证策略

### 4.1 自动化测试（`Tests/AppLocalizationTests/AppIconPackagingTests.swift`）

与现有 `BundlePackagingTests.swift` 同目录，使用 Swift Testing + `ImageIO` / `CoreGraphics`（无需修改 `Package.swift` 依赖）：
1. **`Info.plist` 声明校验**：验证 `AppSupport/Info.plist` 中 `CFBundleIconFile == "AppIcon"`。
2. **源图资产校验**：验证 `AppSupport/AppIconSource.png` 存在且可经 `CGImageSource` 解码为 `1024 × 1024` PNG。
3. **预生成 `.icns` 完整性校验**：
   - 验证 `AppSupport/AppIcon.icns` 存在且文件头 4 字节为 `"icns"`；
   - 通过 `CGImageSource` 解码，确认包含多个分辨率槽位且最高分辨率为 `1024 × 1024`；
   - 采样 `1024 × 1024` 图像的四角像素确认透明（`alpha == 0`），采样中心区域确认不透明（`alpha == 255`），防止出现纯色方底回归。
4. **打包脚本校验**：验证 `scripts/bundle-app.sh` 包含复制并校验 `AppSupport/AppIcon.icns` 到 `${RESOURCES_DIR}/AppIcon.icns` 的逻辑。
5. **生成脚本行为校验**：
   - 验证 `scripts/generate-app-icon.sh` 存在且具备可执行权限；
   - 在临时目录执行 `scripts/generate-app-icon.sh --input AppSupport/AppIconSource.png --output <tmp>/AppIcon.icns --preview-png <tmp>/preview.png`，断言退出码为 `0`、产物均为有效图像且尺寸与透明边距符合规范；
   - 验证传入不存在输入路径或非法参数时返回非零退出码。

### 4.2 视觉与端到端构建验证

1. 生成后使用预览图直观核验 `1024 × 1024` 裁切结果：确认连续圆角形态自然、主体居中、无锯齿、投影在透明安全边距内未被截断。
2. 运行全量 `swift test`，确认所有现有与新增测试 100% 通过且零新增警告。
3. 运行 `./scripts/bundle-app.sh`，核验 `build/JustHighlights.app/Contents/Resources/AppIcon.icns` 存在、`build/JustHighlights.app/Contents/Info.plist` 含 `CFBundleIconFile = AppIcon`，且 `codesign --verify --deep --strict build/JustHighlights.app` 通过。
