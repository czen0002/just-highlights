# JustHighlights

轻量、本地优先的 macOS 原生阅读高亮与笔记工具（macOS 14.0+，SwiftUI + AppKit + SQLite/GRDB FTS5）。

A lightweight, local-first native macOS app for capturing reading highlights and notes across browsers, PDF readers, and any macOS application.

---

## 核心特性 / Features

- **无感全局捕获**：默认 `⌥⇧H` 静默快存（右上角非抢焦点 Toast，支持「添加批注」与「撤销」）、`⌥⇧N` 捕获并弹出快捷批注浮窗（`⌘↩` 保存，`Esc` 取消）。
- **双通道文本提取与剪贴板保护**：优先通过 Accessibility API 读取选中文本；回退至 `⌘C` 时自动备份并无痕还原剪贴板（附带 `org.nspasteboard.TransientType` 标记），且自动修复 PDF 硬换行与断词连字符。
- **来源自动归并**：自动识别 Safari / Chrome / Arc / Edge / Brave / Vivaldi / Opera / Firefox 以及 PDF 阅读器（PDF Expert / Skim / Zotero / Preview 等）的标题、URL 或本地路径。
- **原生三栏管理 + 聚焦看板（`⌘2`）**：支持中英文全文搜索（FTS5 trigram + 1–2 字短词回退）、标签与来源筛选、列表多选合并，以及聚焦看板多列卡片网格拖拽合并（支持 `⌘Z` / `⇧⌘Z` 无损撤销重做与双击快速编辑）。
- **本地 SQLite 与 Markdown 导出**：数据存储在 `~/Library/Application Support/JustHighlights/library.sqlite`，支持单条 `Copy Text`（复制高亮纯文本）与单来源 / 全量 `.md` 导出。

---

## 环境要求 / Requirements

- macOS 14.0 (Sonoma) 或更高版本
- Swift 5.10+（Xcode 15.3+ 或 Apple Command Line Tools）

> **仅安装 Command Line Tools（无 Xcode.app）的机器提示 / CLT-only note**：
> 若本机使用 Apple Command Line Tools 且系统默认 SDK 缺少 SwiftUI 模块（例如 CLT 6.4.2），可指定自带完整 SwiftUI 的 macOS SDK 运行 `swift test`：
> ```bash
> SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test
> ```
> `./scripts/bundle-app.sh` 已内置自动检测逻辑：当 `SDKROOT` 未设置、`xcode-select -p` 指向 `/Library/Developer/CommandLineTools` 且存在 `MacOSX26.5.sdk` 时会自动导出该 `SDKROOT`。

---

## 运行测试 / Running Tests

```bash
swift test
```

在仅安装 CLT 的环境中，按需附带 `SDKROOT`：

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test
```

---

## 构建与运行 `JustHighlights.app` / Build & Bundle

### 1. 快速构建（默认 Ad-hoc 签名）

```bash
./scripts/bundle-app.sh
open build/JustHighlights.app
```

支持通过环境变量切换配置：

```bash
BUILD_CONFIG=release ./scripts/bundle-app.sh
```

> **开源分发 / 从 GitHub Release 下载运行提示**：若首次运行未公证的 `.app` 遇到 Gatekeeper 隔离提示，可执行 `xattr -cr /path/to/JustHighlights.app` 后再打开。

### 2. 配置固定本地自签名证书（强烈推荐 / Recommended for TCC）

macOS 的 **辅助功能（Accessibility）** 权限（TCC）会绑定应用的代码签名。若每次构建使用 Ad-hoc 签名（`-`），重新编译后需要反复在系统设置中重新勾选权限。创建一张本地自签名代码签名证书即可让 macOS 在多次重建间持续记住授权：

1. 打开 **钥匙串访问（Keychain Access）** → 顶部菜单 **钥匙串访问 → 证书助理 → 创建证书…（Certificate Assistant → Create a Certificate…）**
2. 名称填写：`JustHighlights Dev`
3. 身份类型选择：**自签名根证书（Self Signed Root）**
4. 证书类型选择：**代码签名（Code Signing）**
5. 点击创建并保留在「登录（login）」钥匙串中。
6. 使用固定身份打包并签名：

```bash
CODESIGN_IDENTITY="JustHighlights Dev" ./scripts/bundle-app.sh
open build/JustHighlights.app
```

验证签名：

```bash
codesign -dv build/JustHighlights.app
```

---

## 真机端到端手工验收清单 / Manual E2E Verification Checklist

完成构建并启动 `build/JustHighlights.app`（首次启动按 2 步引导授予辅助功能权限）后，可按以下清单逐项验证：

- [ ] **Safari / Chrome / Arc / Firefox**：划选网页文字 → 按 `⌥⇧H` 静默保存，自动抓取网页标题与 URL（Firefox 至少拿到清洗后的标题），多次摘录自动归并到同一来源。
- [ ] **PDF Expert / Skim / Zotero / Preview**：划选跨行段落 → 按 `⌥⇧H` 自动修复硬换行与英文断词连字符，提取文档标题（支持 `AXDocument` 的阅读器自动记录本地路径并可在右栏点击 `Open Source` / `Reveal in Finder`）。
- [ ] **剪贴板无污染验证**：先复制任意文本到剪贴板，连续触发 5 次高亮捕获后按 `⌘V`，仍能粘贴出原剪贴板内容，且剪贴板历史工具未新增临时条目。
- [ ] **捕获并批注**：按 `⌥⇧N`（或点击静默 Toast 上的「添加批注」），输入批注与 `#标签` 后按 `⌘↩` 保存，主窗口即时刷新；按 `Esc` 或点击「取消」关闭浮窗时，通过 `⌥⇧N` 触发的捕获不会入库，通过静默 Toast「添加批注」打开的则保留已静默保存的高亮正文。
- [ ] **看板拖拽合并与撤销**：按 `⌘2` 自动折叠左右栏进入多列卡片网格 → 拖动同源卡片 A 悬停到卡片 B（显示高亮边框与「松手合并」提示）松手合并（空行 `\n\n` 衔接）→ 按 `⌘Z` 完整还原为两条独立卡片（`⇧⌘Z` 可重做）→ 双击卡片打开快速编辑 Sheet 修改正文/批注/标签 → 尝试跨来源拖拽被拒绝并弹出「仅支持合并同一来源的高亮」提示。
- [ ] **复制正文与 Markdown 导出**：单条 `Copy Text` 原样复制高亮纯文本（不含 Markdown 引用符号、批注、标签或来源信息）；单来源 / 全量 `Export MD` 输出符合规范的 Markdown，可直接导入 Obsidian 正常渲染。
