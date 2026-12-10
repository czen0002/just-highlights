# JustHighlights 单条高亮复制纯文本（Copy Text）设计规格

- **日期**：2026-12-11
- **状态**：待评审
- **目标范围**：将应用内 3 处单条高亮复制入口（详情栏工具条、列表右键菜单、看板卡片右键菜单）从复制带 Markdown 引用块/批注/标签/来源的格式，改为仅复制高亮纯文本（`highlight.quote`），并统一文案为 **`Copy Text`**；保持来源级与全库级「导出为 Markdown」文件导出功能不变。

---

## 1. 背景与目标

当前用户在任意高亮上点击 `Copy Markdown` 时，系统调用 `MarkdownExporter.formatSingle(_:)`，将高亮正文包装为 `> ` 引用块，并附加 `批注：...`、`#tag` 与 `— 来源标题/链接`。实际使用中，复制单条高亮的场景通常只需要高亮正文纯文本本身，附加的 Markdown 引用符号、批注、标签与来源会造成粘贴后的二次清理负担。

### 核心目标

- **纯文本复制**：点击单条复制后，剪贴板内容仅为该高亮的正文文本（`detail.highlight.quote`），原样保留正文内部换行与段落结构，不添加 `>`、批注、标签或来源尾注。
- **入口与文案统一**：详情栏工具条、列表右键菜单、看板卡片右键菜单 3 处入口统一更名为 **`Copy Text`**，与详情栏相邻的 **`Open Source`** 保持一致风格。
- **语义对齐与清理死代码**：将 ViewModel 方法从 `copySingleMarkdown(id:)` 替换为 `copyHighlightText(id:)`，移除 `CoreModel` 中已无调用方的 `MarkdownExporter.formatSingle(_:)` 及其私有链接辅助方法。
- **不影响 Markdown 导出**：单来源导出与全部来源导出为 `.md` 文件（`ExportService` + `MarkdownExporter.formatSource` + `MarkdownExporter.safeFileName`）保持完全不变。

---

## 2. 非目标

- 不在单条复制菜单中并存 `Copy Markdown` 与 `Copy Text` 两个选项。
- 不修改「导出为 Markdown」生成的 YAML frontmatter、正文块或文件名规则。
- 不对 `highlight.quote` 做额外的去空格、合并换行或文本清洗（原样复制存储的正文）。

---

## 3. 详细设计与改动边界

### 3.1 `CoreModel`：`Sources/CoreModel/MarkdownExporter.swift`

- 删除 `public static func formatSingle(_ detail: HighlightDetail) -> String`。
- 删除仅服务于 `formatSingle` 的 4 个私有辅助方法：
  - `sourceReference(for:)`
  - `escapeMarkdownLinkText(_:)`
  - `escapeMarkdownLinkDestination(_:)`
  - `fileURLString(forPath:)`
- **保留不变**：
  - `formatSource(_:highlights:exportedAt:)`
  - `safeFileName(forTitle:existingNames:)`
  - `blockquote(_:)`、`singleLine(_:)`、`formatISO8601(_:)`、`yamlQuoted(_:)`、`yamlFlowScalar(_:)`（均仍由 `formatSource` 使用）。

### 3.2 `JustHighlightsUI` ViewModel：`Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`

- 将 `copySingleMarkdown(id: UUID) -> String?` 替换为 `copyHighlightText(id: UUID) -> String?`：
  ```swift
  @discardableResult
  public func copyHighlightText(id: UUID) -> String? {
      let detail = highlights.first(where: { $0.id == id })
          ?? (try? repository.fetchHighlight(id: id))
      guard let detail else {
          return nil
      }
      let quote = detail.highlight.quote
      onCopyText?(quote)
      return quote
  }
  ```
- 查找与空值行为保持不变：先在内存 `highlights` 数组中查找，未命中则回退到 `repository.fetchHighlight(id:)`；找不到时返回 `nil` 且不调用 `onCopyText`。
- 章节注释 `// MARK: - Markdown Copy & Export` 同步调整为 `// MARK: - Copy & Markdown Export`。

### 3.3 `JustHighlightsUI` 视图（3 处入口）

1. **详情栏工具条**（`Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`）：
   - 保留点击前调用 `flushPendingEdits()`，确保用户在详情栏刚编辑但尚未触发防抖保存的正文能立即写入并被复制到。
   - 调用 `_ = vm.copyHighlightText(id: detail.id)`。
   - 按钮常态文案由 `"Copy Markdown"` 改为 `"Copy Text"`，点击后 1.5 秒内仍显示 `"已复制"` 与 `checkmark` 图标。
2. **中间列表右键菜单**（`Sources/JustHighlightsUI/Views/HighlightListView.swift`）：
   - 单选右键菜单项由 `Button("Copy Markdown")` 改为 `Button("Copy Text")`，动作改为 `_ = vm.copyHighlightText(id: id)`。
3. **看板卡片右键菜单**（`Sources/JustHighlightsUI/Views/BoardGridView.swift`）：
   - 卡片右键菜单项由 `Button("Copy Markdown")` 改为 `Button("Copy Text")`，动作改为 `_ = vm.copyHighlightText(id: detail.id)`。

---

## 4. 测试与验证策略

### 4.1 单元测试变更

- **`Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`**：
  - 将原 `copySingleMarkdownFormatting` 替换为 `copyHighlightTextReturnsPlainQuote`：
    - 构造包含多段落正文、批注、标签及来源的高亮；
    - 断言 `vm.copyHighlightText(id:)` 返回值与 `onCopyText` 回调收到的文本均严格等于 `saved.highlight.quote`（不含 `>`、`批注：`、`#` 或来源标题/链接）；
    - 断言查询不存在的 `UUID()` 时返回 `nil` 且不会再次触发 `onCopyText`；
    - 断言当目标高亮不在当前筛选后的 `vm.highlights` 列表中但存在于数据库时，回退查询仍可正确复制纯文本。
- **`Tests/CoreModelTests/HighlightMergerAndMarkdownTests.swift`**：
  - 移除仅针对已删除的 `MarkdownExporter.formatSingle` 的两个测试函数（`singleMarkdownFormat`、`singleMarkdownEdgeCases`）。
  - 在 `sourceExportEdgeCases` 中补充包含 `\r\n` 与空行的多段落 `quote` 断言，确保 `MarkdownExporter.formatSource` 使用的 `blockquote(_:)` 分行行为仍保持测试覆盖。

### 4.2 构建与端到端验证

- 执行 `swift test` 确认所有测试套（`CoreModelTests`、`StorageTests`、`CaptureEngineTests`、`JustHighlightsUITests`）全量通过。
- 执行 `./scripts/bundle-app.sh` 确认应用打包成功。
