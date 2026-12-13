# JustHighlights 导出 Markdown 移除单条高亮时间戳设计规格

- **日期**：2026-12-13
- **状态**：待评审
- **目标范围**：修改 `MarkdownExporter.formatSource(_:highlights:exportedAt:)` 的输出格式，移除每条高亮块末尾附带的时间戳（`yyyy-MM-dd HH:mm` 及紧邻分隔符 ` · `），保持 YAML frontmatter（含 `exported_at`）、正文引用块、批注、标签、排序规则、分隔线与文件命名规则不变。

---

## 1. 背景与目标

当前导出的 `.md` 文件中，每条高亮块底部都会输出创建时间（`yyyy-MM-dd HH:mm`）：
- 无标签高亮会额外输出一行单独的时间戳；
- 有标签高亮会在标签后拼接 ` · yyyy-MM-dd HH:mm`。

阅读与归档场景下，单条高亮时间戳会打断阅读节奏并增加冗余内容。本次调整将其统一移除。

### 核心目标

- **移除单条高亮时间戳**：导出文件中每条高亮不再附带 `yyyy-MM-dd HH:mm` 时间文本，也不再在标签后输出 ` · ` 分隔符。
- **保留其余所有导出内容与结构**：
  - 文档顶部 YAML frontmatter（`title`、`source_type`、`url`/`file`、`app`、`tags`、`exported_at`）保持不变；
  - 一级标题 `# <title>`（或空标题时的 `# Untitled`）保持不变；
  - 高亮排序顺序保持不变（按 `createdAt` 升序，同时间按 `id.uuidString` 升序）；
  - 每条高亮的正文引用块（`> ...`）、可选批注（`**Note:** ...`）与可选标签（`` `#tag1` `#tag2` ``）保持不变；
  - 多条高亮之间仍以 `\n\n---\n\n` 分隔，文档末尾不额外追加 `---`；
  - 单来源导出（`ExportService.exportSource`）与全量导出（`ExportService.exportAllSources`）共用 `MarkdownExporter.formatSource`，同步生效。

---

## 2. 非目标

- 不移除 YAML frontmatter 中的 `exported_at` 字段。
- 不新增「导出时是否包含单条高亮时间戳」的配置开关或设置页 UI。
- 不修改应用内列表视图、详情栏、看板卡片或快速编辑浮窗中的时间展示逻辑。
- 不修改 `MarkdownExporter.safeFileName(forTitle:existingNames:)` 或 `ExportService` 的目录/文件写入逻辑。

---

## 3. 详细设计与输出规范

### 3.1 `CoreModel`：`Sources/CoreModel/MarkdownExporter.swift`

在 `MarkdownExporter.formatSource(_:highlights:exportedAt:)` 中：
1. 移除 `timestampFormatter`（`DateFormatter`）与每条高亮的 `timestamp` 计算。
2. 调整每条高亮块的 `parts` 拼装逻辑：
   - 始终加入 `blockquote(detail.highlight.quote)`；
   - `trimmedNote` 非空时，加入 `**Note:** \(trimmedNote)`；
   - `formattedTags` 非空时，仅加入 `formattedTags.joined(separator: " ")`（不再拼接 ` · \(timestamp)`）；
   - `formattedTags` 为空时，不再追加任何元数据行。
3. 同一高亮块内各部分仍以 `\n\n` 连接；多条高亮块之间仍以 `\n\n---\n\n` 连接；文档以单个 `\n` 结尾。

### 3.2 各组合导出样例

1. **无批注、无标签的多条高亮**：
   ```markdown
   > First highlight quote

   ---

   > Second highlight quote
   ```
2. **仅有批注的高亮**：
   ```markdown
   > Highlight quote

   **Note:** My note
   ```
3. **仅有标签的高亮**：
   ```markdown
   > Highlight quote

   `#tag1` `#tag2`
   ```
4. **同时包含批注与标签的高亮**：
   ```markdown
   > Highlight quote

   **Note:** My note

   `#tag1` `#tag2`
   ```

---

## 4. 测试与验证策略

### 4.1 单元测试

- **`Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift`**：
  - 新增并加强 `MarkdownExporter.formatSource` 格式断言，覆盖以下 4 种高亮组合与整篇文档精确输出：
    1. 无批注、无标签的多条高亮：验证两条引用块之间严格为 `\n\n---\n\n`，不包含 `yyyy-MM-dd HH:mm` 时间戳且末尾无多余 `---`；
    2. 仅有标签的高亮：验证输出为 `` `#tag` ``，不包含 ` · ` 与时间戳；
    3. 有批注 + 有标签的高亮：验证 `> quote`、`**Note:** ...` 与 `` `#tag` `` 之间严格以 `\n\n` 分隔，不含 ` · ` 与时间戳；
    4. 保留验证：YAML frontmatter（含 `exported_at`）、转义规则、高亮按 `createdAt` 升序排列及空高亮列表导出行为不变。
- **`Tests/StorageTests/StorageMergeAndExportTests.swift`**：
  - 在 `exportSingleSourceAndMissingSource` 中补充断言，确认写入磁盘的 `.md` 文件不含单条高亮时间戳分隔符（` · `）及单条高亮 `yyyy-MM-dd HH:mm` 时间文本，同时保留 frontmatter 的 `exported_at`。

### 4.2 构建与端到端验证

- 全量执行 `swift test`（在当前纯 CLT 环境下按 `scripts/bundle-app.sh` 同样方式指定对应 `SDKROOT`），确认所有测试套 100% 通过且零新增编译警告。
- 执行 `./scripts/bundle-app.sh`，确认 `build/JustHighlights.app` 打包与签名验证通过。
