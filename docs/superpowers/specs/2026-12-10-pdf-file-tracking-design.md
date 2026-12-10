# JustHighlights 本地 PDF 移动与删除追踪设计规格

- **日期**：2026-12-10
- **状态**：待评审
- **目标范围**：为本地 PDF 来源（`SourceKind.pdf`）补齐文件移动/重命名后的同盘自动追踪（macOS `URL.bookmarkData`）、再次捕获防分裂、删除/废纸篓状态提示与手动重新定位能力。

---

## 1. 背景与目标

`v1.0.3` 解决了 PDF Expert 等无 `AXDocument` 阅读器的本地路径提取问题。但当用户后续在 Finder 中**移动、重命名或删除**本地 PDF 文件时，当前行为存在以下缺口：

1. **点击无反馈**：`HighlightInspectorView` 的 `Open Source` 与 `Reveal in Finder` 仅检查路径字符串非空，文件移除后点击会静默失败或仅切到 Finder 却不定位文件。
2. **移动/改名后来源分裂**：PDF 移动到新目录或重命名后，再次划词会生成新的 `file:<newPath>` 归并键，与旧来源分裂。
3. **重绑流程繁琐**：文件移动或替换后，用户只能手动拷贝粘贴完整路径字符串，且无法自动同步 `canonical_key`。

### 核心目标

- **数据永不丢失**：原 PDF 移动或删除绝不影响已保存的高亮、批注、标签、全文搜索与 Markdown 导出。
- **同盘移动/重命名自动跟随**：利用 macOS `URL.bookmarkData` 按需追踪同一磁盘卷内的移动与重命名；无论是查看/打开/定位旧记录，还是对移动后的 PDF 再次划词，均自动更新路径并保持单一来源。
- **标题稳定**：文件重命名、自动追踪或手动重新定位后，**保持原来源 `title` 不变**，不覆盖用户原定或自定义标题。
- **删除/移入废纸篓明确反馈**：显式识别废纸篓中的文件为已删除；界面展示清晰缺失状态与提示，并提供一键「重新定位…」/「关联文件…」文件选择器。
- **零常驻开销**：完全按需解析，不启用后台 `FSEvents` / 文件描述符常驻监听，不引入新系统权限。

---

## 2. 架构总览与模块边界

沿用既有 5 层单向依赖架构，**不修改 `CaptureEngine` 与 `CaptureCoordinator` 接口**：

- **`CoreModel`**：`Source` 增加可空 `fileBookmark: Data? = nil`。
- **`Storage`**：
  - `DatabaseManager` 增加 GRDB `v2_source_file_bookmark` 迁移；
  - 新增 `LocalFileTracker.swift`（`LocalFileTracking` 协议 + `LiveLocalFileTracker` 默认实现，纯 `Foundation`）；
  - `HighlightRepository` / `SQLiteHighlightRepository` 扩展按需解析、移动自愈、捕获归并、重新定位与路径冲突保护。
- **`JustHighlightsUI`**：
  - `LibraryViewModel` 管理单来源文件状态缓存、按需校验、安全打开/定位（支持注入回调以便单测）与重新定位；
  - `HighlightInspectorView` 展示缺失态警告与操作按钮，提供 `NSOpenPanel` 重新定位/关联文件入口；
  - `MainWindowView` 识别「已更新…」为成功提示而非错误提示。

---

## 3. 数据模型与数据库迁移

### 3.1 `CoreModel` 变更

`Sources/CoreModel/Models.swift`：

- `Source` 新增属性：
  ```swift
  public var fileBookmark: Data?
  ```
- `Source.init(...)` 在 `filePath: String? = nil` 之后新增默认参数 `fileBookmark: Data? = nil`，保持所有现有调用方零改动。

### 3.2 GRDB Schema 迁移

`Sources/Storage/DatabaseManager.swift`：

- 在 `migrator` 中追加迁移 `"v2_source_file_bookmark"`：
  ```sql
  ALTER TABLE sources ADD COLUMN file_bookmark BLOB;
  ```
- 既有 `v1_initial` 数据库记录的 `file_bookmark` 默认为 `NULL`，将在后续查看、打开、定位或再次捕获命中时按需惰性补建。

### 3.3 错误与解析结果类型

`Sources/Storage/HighlightRepository.swift`：

- `StorageError` 新增：
  - `case duplicateSourceCanonicalKey(String)`（中文描述：`"该本地文件已对应另一个来源，请在左侧使用「合并到其他来源…」整合高亮"`）
  - `case invalidLocalFilePath(String)`（中文描述：`"所选本地文件不存在或无法访问"`）
- 新增公开枚举 `LocalFileResolution: Equatable, Sendable`：
  ```swift
  public enum LocalFileResolution: Equatable, Sendable {
      case noFilePath
      case available(path: String)
      case relocated(oldPath: String, newPath: String)
      case missing(lastKnownPath: String)
  }
  ```
- `HighlightRepository` 协议新增两个方法：
  - `func resolveLocalFile(sourceID: UUID) throws -> LocalFileResolution`
  - `func relocateSourceFile(id: UUID, newPath: String) throws -> Source`

---

## 4. 本地文件追踪服务（`Storage/LocalFileTracker.swift`）

### 4.1 协议与数据结构

```swift
public struct ResolvedLocalFile: Equatable, Sendable {
    public let path: String
    public let isStale: Bool

    public init(path: String, isStale: Bool) {
        self.path = path
        self.isStale = isStale
    }
}

public protocol LocalFileTracking: Sendable {
    func normalizePath(_ rawPath: String) -> String?
    func isAccessibleLocalFile(atPath path: String) -> Bool
    func createBookmark(forPath path: String) -> Data?
    func resolveBookmark(_ data: Data) -> ResolvedLocalFile?
    func isSameFile(pathA: String, pathB: String) -> Bool
}
```

### 4.2 `LiveLocalFileTracker` 行为规格

1. **`normalizePath(_ rawPath:)`**：
   - 去除首尾空白换行；为空返回 `nil`；
   - 执行 `(trimmed as NSString).expandingTildeInPath` 再执行 `standardizingPath`。
2. **废纸篓判定（`internal static func isTrashURL(_ url: URL, fileManager: FileManager)`）**：
   - 使用 `fileManager.getRelationship(&relationship, of: .trashDirectory, in: .userDomainMask, toItemAt: url)`，若 `relationship == .contains || relationship == .same` 判定为废纸篓内文件；
   - 兜底检查标准化路径组件中是否包含 `.Trash` 或 `.Trashes`（覆盖外接卷或非当前用户域废纸篓）。
3. **`isAccessibleLocalFile(atPath:)`**：
   - 标准化路径后检查 `FileManager.default.fileExists(atPath: normalized, isDirectory: &isDir)`，要求存在且 `!isDir`；
   - 校验 `!isTrashURL(fileURL)`。
4. **`createBookmark(forPath:)`**：
   - 仅当 `isAccessibleLocalFile(atPath:)` 为 `true` 时，调用 `URL(fileURLWithPath: normalized).bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)`；失败返回 `nil`。
5. **`resolveBookmark(_ data:)`**：
   - 调用 `URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isStale)`；
   - 校验结果 `isFileURL`，且标准化后的路径满足 `isAccessibleLocalFile(atPath:)`（若文件已删除、变为目录或已移入废纸篓，均返回 `nil`）；
   - 成功返回 `ResolvedLocalFile(path: resolvedPath, isStale: isStale)`。
6. **`isSameFile(pathA:pathB:)`**：
   - 优先比较两个路径的 `URLResourceKey.fileResourceIdentifierKey`（通过 `isEqual` 比较 `NSObjectProtocol`）；
   - 若任一路径无法读取 resource identifier，回退比较两者的 `resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false)`（解决 macOS `/var` 与 `/private/var` 软链差异）。

---

## 5. 仓库层核心数据流（`SQLiteHighlightRepository`）

`SQLiteHighlightRepository.init(dbWriter:fileTracker:)` 默认注入 `LiveLocalFileTracker()`。所有查询 `sources` 的 SQL（`highlightSourceColumnsSQL`、`fetchSourceSummaries`、`fetchSource`、`upsertSource`）同步读取 `file_bookmark`。

### 5.1 捕获归并（`saveCaptured` → `upsertSource`）

在写事务内按以下顺序执行：

1. **步骤 1 — 精确 `canonical_key` 命中**：
   - 查询 `WHERE canonical_key = ?`；
   - 若命中：沿用既有 `url` / `filePath` 补全逻辑；若 `existing.kind == .pdf`、合并后 `filePath` 非空且 `existing.fileBookmark == nil`，尝试 `fileTracker.createBookmark(forPath:)` 惰性补建并写入 `file_bookmark`。
2. **步骤 2 — 未命中时的 PDF 移动/重命名归并**：
   - 仅当 `captured.kind == .pdf` 且 `captured.filePath` 规范化后非空（记为 `capturedPath`）时触发；
   - 查询所有 `kind = 'pdf' AND file_bookmark IS NOT NULL` 的已有来源（按 `updated_at DESC`）；
   - **快筛优化**：跳过 `existing.filePath` 当前仍可通过 `fileTracker.isAccessibleLocalFile(atPath:)` 访问且与 `capturedPath` 不是同一文件的来源（常规新增 PDF 几乎零 Bookmark 解析开销）；
   - 对剩余候选来源解析 `file_bookmark`：若 `resolved` 非空且 `fileTracker.isSameFile(pathA: resolved.path, pathB: capturedPath)` 为 `true`：
     - 原地更新该来源：`file_path = capturedPath`、`canonical_key = captured.canonicalKey`、`file_bookmark = fileTracker.createBookmark(forPath: capturedPath) ?? existing.fileBookmark`、`updated_at = max(existing.updatedAt, timestamp)`；
     - **保持 `title`、`id`、`created_at` 不变**，直接返回该来源。
3. **步骤 3 — 仍未命中则新建来源**：
   - 若 `captured.kind == .pdf` 且 `captured.filePath` 非空，生成初始 `file_bookmark` 一并写入 `sources`。

### 5.2 按需解析与自愈（`resolveLocalFile(sourceID:)`）

1. 查询指定 `sourceID`（不存在则抛出 `StorageError.sourceNotFound`）。
2. 若 `source.filePath` 为 `nil` 或空串，返回 `.noFilePath`。
3. 规范化 `currentPath = fileTracker.normalizePath(source.filePath)`（若为空返回 `.noFilePath`）：
   - **路径有效分支（先查路径，兼容原子保存）**：若 `fileTracker.isAccessibleLocalFile(atPath: currentPath)` 为 `true`：
     - 若 `source.kind == .pdf`：当 `source.fileBookmark == nil`，或已有 `fileBookmark` 解析失败（例如原子替换后旧 inode 消失）、已过期（`isStale`）、或指向不同文件时，顺手用 `fileTracker.createBookmark(forPath: currentPath)` 刷新 `file_bookmark` 并写回数据库（不改动 `updated_at`，避免打乱侧栏排序）；
     - 返回 `.available(path: currentPath)`。
   - **路径失效分支（尝试 Bookmark 自愈）**：若 `source.fileBookmark` 非空且 `fileTracker.resolveBookmark(bookmark)` 返回有效的 `resolved`：
     - 规范化 `newPath = resolved.path`；
     - 刷新 `refreshedBookmark = resolved.isStale ? (fileTracker.createBookmark(forPath: newPath) ?? bookmark) : bookmark`；
     - 计算 `candidateKey = URLNormalizer.canonicalKey(kind: source.kind, url: source.url, filePath: newPath, appBundleID: source.appBundleID, cleanedTitle: source.title)`；
     - 检查是否存在其他来源（`id != source.id`）已占用 `candidateKey`：若无冲突则同步更新 `canonical_key = candidateKey`，若有冲突则保留原 `canonical_key`（不抛出错误，保证用户仍可打开移动后的文件）；
     - 写入新的 `file_path = newPath`、`file_bookmark = refreshedBookmark`（**保持 `title` 不变**）；
     - 返回 `.relocated(oldPath: currentPath, newPath: newPath)`。
   - **缺失分支**：返回 `.missing(lastKnownPath: currentPath)`。

### 5.3 手动重新定位（`relocateSourceFile(id:newPath:)`）

1. 校验 `source` 存在（否则抛出 `StorageError.sourceNotFound`）。
2. 规范化 `newPath` 并校验 `fileTracker.isAccessibleLocalFile(atPath:)`（否则抛出 `StorageError.invalidLocalFilePath`）。
3. 计算新 `canonicalKey = URLNormalizer.canonicalKey(kind: source.kind, url: source.url, filePath: normalizedNewPath, appBundleID: source.appBundleID, cleanedTitle: source.title)`。
4. 若存在其他来源（`id != id`）已占用该 `canonicalKey`，抛出 `StorageError.duplicateSourceCanonicalKey(canonicalKey)`（不修改任何记录）。
5. 生成新 `file_bookmark = fileTracker.createBookmark(forPath: normalizedNewPath)`，原地更新 `file_path`、`file_bookmark`、`canonical_key`、`updated_at`（**保持 `title` 不变**），返回更新后的 `Source`。

### 5.4 手动编辑来源元信息（`updateSourceMetadata`）

- 当 `existing.kind == .pdf` 且规范化后的 `filePath` 相比原值发生变化时：
  - **改为非空新路径**：计算新 `canonicalKey = "file:\(standardized)"`；若与其他来源冲突抛出 `StorageError.duplicateSourceCanonicalKey`；同步写入新 `file_path`、`canonical_key` 及 `file_bookmark = fileTracker.createBookmark(forPath: standardized)`（若用户手动键入尚不存在的路径，则 `file_bookmark` 置 `nil`）。
  - **清空路径（`nil`）**：将 `file_path = nil`、`file_bookmark = nil`；若回退键 `app:<bundleID>:<title>` 未与其他来源冲突则更新 `canonical_key`，若冲突则保留原 `canonical_key` 以避免阻断清空操作。
- 若 `filePath` 未变，仅更新 `title`、`url`、`updated_at` 与 FTS，不改动 `file_bookmark` 和 `canonical_key`。

---

## 6. UI 交互与状态反馈（`JustHighlightsUI`）

### 6.1 `LibraryViewModel`

- 新增公开状态枚举：
  ```swift
  public enum SourceLocalFileStatus: Equatable, Sendable {
      case unknown
      case available(path: String)
      case missing(lastKnownPath: String)
  }
  ```
- 新增 `@Published public private(set) var sourceFileStatuses: [UUID: SourceLocalFileStatus] = [:]` 与读取方法 `localFileStatus(for sourceID: UUID) -> SourceLocalFileStatus`。
- `LibraryViewModel.init` 新增两个默认可选回调（保持现有调用方零破坏，便于单元测试验证）：
  - `onOpenURL: (@MainActor (URL) -> Void)? = nil`（默认 `{ NSWorkspace.shared.open($0) }`）
  - `onRevealFile: (@MainActor (URL) -> Void)? = nil`（默认 `{ NSWorkspace.shared.activateFileViewerSelecting([$0]) }`）
- 核心方法：
  1. `refreshLocalFileStatus(for sourceID: UUID)`：
     - 调用 `repository.resolveLocalFile(sourceID:)`；
     - `.available(path)` → `sourceFileStatuses[sourceID] = .available(path: path)`；
     - `.relocated(_, newPath)` → `sourceFileStatuses[sourceID] = .available(path: newPath)`，调用 `reload()` 与 `onMutation?()` 刷新视图；
     - `.missing(lastKnownPath)` → `sourceFileStatuses[sourceID] = .missing(lastKnownPath: lastKnownPath)`；
     - `.noFilePath` → 移除 `sourceFileStatuses[sourceID]`。
  2. `openLocalFile(for sourceID: UUID)` 与 `revealLocalFileInFinder(for sourceID: UUID)`：
     - 每次点击前实时调用 `repository.resolveLocalFile(sourceID:)`；
     - 若 `.available(path)` → 调用 `onOpenURL` / `onRevealFile`；
     - 若 `.relocated(_, newPath)` → 更新状态、`reload()`、`onMutation?()`，并用 `newPath` 调用 `onOpenURL` / `onRevealFile`；
     - 若 `.missing(lastKnownPath)` → 更新状态为 `.missing`，设置 `bannerNotice = "本地文件不存在，可能已被移动或删除，请点击「重新定位…」更新路径。"`，不调用 `onOpenURL` / `onRevealFile`。
  3. `relocateSourceFile(id sourceID: UUID, to fileURL: URL)`：
     - 调用 `repository.relocateSourceFile(id: sourceID, newPath: fileURL.path(percentEncoded: false))`；
     - 成功 → 更新 `sourceFileStatuses[sourceID] = .available(path: updated.filePath ?? ...)`、`reload()`、`onMutation?()`、`bannerNotice = "已更新本地文件路径"`；
     - 失败 → 捕获 `StorageError`（含 `duplicateSourceCanonicalKey`）并写入 `bannerNotice`。

### 6.2 `HighlightInspectorView` 与 `MainWindowView`

- **触发校验时机**：
  - `onAppear` 与 `primarySelectedHighlight` 切换到新的 `source.id` 时，若为 PDF 或存在 `filePath`，调用 `vm.refreshLocalFileStatus(for: source.id)`；
  - `flushSourceSave` 完成后重新调用 `vm.refreshLocalFileStatus(for: sourceID)`。
- **顶部工具栏 `Open Source`**：
  - 点击前先调用 `flushPendingEdits()`；
  - 若为网页 URL，继续走 `NSWorkspace.shared.open(url)`；
  - 若为本地文件，走 `vm.openLocalFile(for: detail.source.id)`（即使当前标记为 `.missing` 仍允许点击，以便用户从废纸篓恢复或挂载外接盘后直接重试；若仍缺失则弹出明确提示）。
- **来源信息卡片「本地文件」区**：
  - `.available` / `.unknown`（首帧尚未完成校验前，避免闪烁）：显示 `本地文件` + `Reveal in Finder`（点击先 `flushPendingEdits()` 再调 `vm.revealLocalFileInFinder(for: source.id)`）+ 路径输入框。
  - `.missing`：
    - `本地文件` 旁显示橙色提示标签（`exclamationmark.triangle.fill` + `"文件不存在"`）；
    - 右侧操作按钮为 **`重新定位…`**；
    - 路径输入框下方显示一行说明：`"原文件已被移动或删除，已有高亮不受影响，可点击「重新定位…」绑定新路径。"`
  - 无路径的 PDF 来源（`source.kind == .pdf` 且路径为空）：右侧提供 **`关联文件…`** 按钮。
- **`NSOpenPanel` 重新定位面板（`LibraryFilePanels.choosePDFFile(initialPath:)`）**：
  - `allowedContentTypes = [.pdf]`、`canChooseFiles = true`、`canChooseDirectories = false`、`allowsMultipleSelection = false`；
  - 若 `initialPath` 所在父目录仍存在，自动定位到该父目录。
- **`MainWindowView.forwardBannerNoticeIfNeeded`**：
  - 将成功提示判定更新为 `let isError = !(notice.hasPrefix("已导出") || notice.hasPrefix("已更新"))`，确保重新定位成功展示非错误态轻提示。

---

## 7. 测试与验收策略（TDD）

### 7.1 自动化测试

1. **`StorageTests`（新增独立测试文件 `Tests/StorageTests/StorageLocalFileTrackingTests.swift`）**：
   - `v1_initial → v2_source_file_bookmark` 迁移测试：既有 PDF 记录无损迁移，且在 `resolveLocalFile` 或再次捕获时惰性补建 `file_bookmark`。
   - 真实 APFS 临时文件测试（`FileManager.default.temporaryDirectory`）：
     - 捕获 PDF → 同盘跨目录移动并重命名 → `resolveLocalFile` 返回 `.relocated`，更新 `file_path` / `canonical_key` / `file_bookmark` 且**保持 `title` 不变**；
     - 移动并重命名后调用 `saveCaptured` 再次捕获 → 归并到原来源，不产生重复来源，**保持 `title` 不变**；
     - 同路径原子替换（删除原文件并在原路径写入新 inode 文件）→ `resolveLocalFile` 返回 `.available` 且不误判缺失；
     - 删除原文件 → `resolveLocalFile` 返回 `.missing`，高亮与批注完好保留。
   - 废纸篓判定测试：`LiveLocalFileTracker.isTrashPath` 对 `~/.Trash/...` 与 `/Volumes/Disk/.Trashes/501/...` 返回 `true`，且通过 stub `LocalFileTracking` 验证 Bookmark 指向废纸篓时返回 `.missing`。
   - `relocateSourceFile` 与 `updateSourceMetadata` 测试：
     - 正常重绑更新路径、Bookmark 与 `canonical_key`，保持 `title` 不变；
     - 目标路径已被另一来源占用时抛出 `StorageError.duplicateSourceCanonicalKey`，双方数据均不被破坏；
     - 手动编辑/清空 PDF 路径时同步更新/清空 `file_bookmark`。
2. **`JustHighlightsUITests`（新增或扩充 `LibraryViewModel` 回归测试）**：
   - 选中已移动 PDF 来源时，`refreshLocalFileStatus` 自动自愈并更新 `sourceFileStatuses` 为 `.available(newPath)` 与最新 `source.filePath`；
   - 点击缺失 PDF 的 `openLocalFile` / `revealLocalFileInFinder` 不触发 `onOpenURL` / `onRevealFile`，更新状态为 `.missing` 并设置预期 `bannerNotice`；
   - 点击已移动 PDF 的 `openLocalFile` / `revealLocalFileInFinder` 自动自愈并用新路径触发回调；
   - `relocateSourceFile` 成功路径（状态恢复 `.available`、`bannerNotice == "已更新本地文件路径"`）与冲突路径（保留数据并提示合并来源）。

### 7.2 真机端到端验收清单

- [ ] 在 PDF Expert 捕获某本地 PDF 高亮 → 在 Finder 将该 PDF 移动到另一文件夹并重命名 → 切回 JustHighlights 选中该高亮或点击 `Open Source` / `Reveal in Finder`，路径自动更新为新位置且可直接打开/定位，来源标题保持不变。
- [ ] 对已移动并重命名的 PDF 在 PDF Expert 中再次划词捕获 → 自动归入原来源，左侧不出现重复来源。
- [ ] 将 PDF 移入废纸篓（`⌘⌫`）→ 切回 JustHighlights 查看该来源，已有高亮完好保留，右侧显示「文件不存在」提示与「重新定位…」按钮，点击 `Open Source` 弹出明确提示而非静默无响应。
- [ ] 点击「重新定位…」选择新位置的 PDF → 状态恢复正常，`Open Source` / `Reveal in Finder` 可用；若选择已存在另一来源的 PDF，提示使用「合并到其他来源…」。
