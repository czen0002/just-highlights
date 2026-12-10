# JustHighlights 批量删除所选高亮（Batch Delete Highlights）设计规格

- **日期**：2026-12-11
- **状态**：待评审
- **目标范围**：在任意视图多选多条高亮（不限是否属于同一来源）时，在**中间列表右键菜单**与**右侧多选详情栏**均新增「删除所选高亮」操作，点击后弹出确认对话框显示将删除的高亮条数，确认后在单次 SQLite 事务内永久删除所选高亮及其 FTS5 索引并清理孤立标签。

---

## 1. 背景与目标

当前用户在中间列表（`HighlightListView`）中多选多条高亮后：
- 右键菜单仅展示「合并所选高亮」（且跨来源时为禁用状态），没有批量删除入口；
- 右侧多选详情栏（`HighlightInspectorView.multiSelectionInspector`）也仅在同来源时展示「合并所选高亮」按钮，无法直接删除所选的多条高亮。

用户若想清理某来源或某视图下的多条高亮，只能逐条删除，效率较低。

### 核心目标

- **双入口一致支持**：多选（`count > 1`）时，中间列表右键菜单与右侧多选详情栏均提供破坏性操作「删除所选高亮」。
- **任意视图均可用**：无论在单来源视图，还是在「全部高亮」「无批注」或标签视图中跨来源多选，「删除所选高亮」均可执行（不受合并操作的同来源限制）。
- **防误删确认**：点击「删除所选高亮」后弹出确认对话框，明确提示即将删除的高亮条数（`确定要删除所选的 N 条高亮吗？此操作无法撤销。`），确认后才执行删除；弹窗打开瞬间快照待删 ID 集合，避免确认前选区变动导致误删。
- **事务级原子删除**：在存储层提供批量删除接口，单次 SQLite 写事务内完成高亮记录删除、FTS5 索引同步删除与孤立标签清理，ViewModel 仅触发一次状态刷新与一次外部变更通知。
- **保持现有行为兼容**：单条高亮的右键删除、详情栏单条删除、看板卡片右键删除、合并高亮及 `⌘Z` 撤销均保持原样；删除某来源下的全部高亮后，仍保留该来源记录（与现有单条 `deleteHighlight(id:)` 行为一致）。

---

## 2. 非目标

- 不为批量删除实现 `⌘Z` 撤销（与详情栏删除高亮、侧边栏删除来源保持一致，采用确认弹窗防误删）。
- 不修改单条高亮在列表右键菜单和看板右键菜单中的即时删除交互。
- 不在删除某来源的最后一条高亮时自动删除来源记录（`deleteHighlightAndPruneEmptySource` 仍仅用于快速捕获取消流程）。
- 不为看板模式（`BoardGridView`）新增多选机制（当前看板模式本身不支持多选）。
- 不新增键盘 `Delete` / `Backspace` 快捷键批量删除（避免与文本编辑焦点冲突，超出本次需求范围）。

---

## 3. 详细设计与改动边界

### 3.1 `Storage` 层

#### `Sources/Storage/HighlightRepository.swift`
- 在 `HighlightRepository` 协议中新增方法：
  ```swift
  func deleteHighlights(ids: Set<UUID>) throws
  ```

#### `Sources/Storage/SQLiteHighlightRepository.swift`
- 实现 `public func deleteHighlights(ids: Set<UUID>) throws`：
  - 当 `ids.isEmpty` 时直接返回，不开启写事务。
  - 将 `ids` 转为 `[String]`（`uuidString`），在单次 `dbWriter.write { db in ... }` 事务中按 `chunkSize = 500` 分块（复用 `fetchTagsByHighlightID` 的分块模式，避免超过 SQLite 绑定参数上限）执行：
    1. `DELETE FROM highlights WHERE id IN (?, ...)`（外键 `ON DELETE CASCADE` 自动级联删除 `highlight_tags` 关联行）；
    2. `DELETE FROM highlights_fts WHERE highlight_id IN (?, ...)`。
  - 所有分块完成后，在事务末尾调用一次 `try cleanupOrphanTags(db)`。
  - 若集合中包含数据库中不存在的 UUID，SQL `DELETE` 静默忽略并正常删除其余存在的记录（幂等、不抛错）。
  - 不删除关联的 `sources` 记录。
- 简化现有 `public func deleteHighlight(id: UUID) throws`：直接委托给 `try deleteHighlights(ids: [id])`，保证单条与批量删除语义完全一致且无重复代码。

#### 测试桩同步：`Tests/CaptureCoordinatorTests/CaptureCoordinatorTests.swift`
- 在实现 `HighlightRepository` 的 `FailingSaveRepository` 中补齐转发方法：
  ```swift
  func deleteHighlights(ids: Set<UUID>) throws {
      try inner.deleteHighlights(ids: ids)
  }
  ```

---

### 3.2 `JustHighlightsUI` ViewModel 层

#### `Sources/JustHighlightsUI/ViewModels/LibraryViewModel.swift`
- 新增批量删除方法：
  ```swift
  public func deleteHighlights(ids: Set<UUID>) {
      guard !ids.isEmpty else { return }
      do {
          try repository.deleteHighlights(ids: ids)
          selectedHighlightIDs.subtract(ids)
          reload()
          onMutation?()
      } catch {
          bannerNotice = "删除高亮失败：\(error.localizedDescription)"
      }
  }
  ```
- 现有 `public func deleteHighlight(id: UUID)` 直接委托给 `deleteHighlights(ids: [id])`。
- 状态一致性说明：
  - 删除成功后，一次性从 `selectedHighlightIDs` 移除已删 ID、执行一次 `reload()` 更新 `sources`/`tags`/`counts`/`highlights`、触发一次 `onMutation?()` 同步菜单栏与其他窗口。
  - 若当前处于 `.tag(tagID)` 筛选视图且批量删除导致该标签成为孤立标签并被清理，`reload()` 内现有逻辑会自动将 `filter` 回退为 `.all`。
  - 若存储层抛错，保留原有数据库状态与选区，并设置 `bannerNotice`（由 `MainWindowContentView` 转为错误提示 Toast）。

---

### 3.3 `JustHighlightsUI` 视图层

#### `Sources/JustHighlightsUI/Views/HighlightListView.swift`
- 新增本地状态：`@State private var pendingBatchDeleteIDs: Set<UUID>?`。
- 在 `.contextMenu(forSelectionType: UUID.self) { selectedIDs in ... }` 中：
  - `selectedIDs.count == 1`：保持现有菜单项不变（`合并所选高亮` 禁用 + `Divider()` + `Copy Text` + `删除高亮`）。
  - `selectedIDs.count > 1`：在 `合并所选高亮` 下方追加：
    ```swift
    Divider()

    Button("删除所选高亮", role: .destructive) {
        pendingBatchDeleteIDs = selectedIDs
    }
    ```
  - `selectedIDs.isEmpty`：保持现有行为不变（不展示批量删除按钮）。
- 将 `body` 中的 `if vm.highlights.isEmpty { ... } else { List(...) ... }` 包裹在 `Group` 内，并在外层 `Group` 上挂载确认弹窗（避免列表刷新变空时提前销毁弹窗）：
  ```swift
  .alert(
      "删除所选高亮",
      isPresented: Binding(
          get: { pendingBatchDeleteIDs != nil },
          set: { presented in
              if !presented {
                  pendingBatchDeleteIDs = nil
              }
          }
      ),
      presenting: pendingBatchDeleteIDs
  ) { ids in
      Button("取消", role: .cancel) {
          pendingBatchDeleteIDs = nil
      }
      Button("删除", role: .destructive) {
          pendingBatchDeleteIDs = nil
          vm.deleteHighlights(ids: ids)
      }
  } message: { ids in
      Text("确定要删除所选的 \(ids.count) 条高亮吗？此操作无法撤销。")
  }
  ```

#### `Sources/JustHighlightsUI/Views/HighlightInspectorView.swift`
- 新增本地状态：`@State private var pendingBatchDeleteIDs: Set<UUID>?`。
- 在 `multiSelectionInspector` 中，无论 `vm.canMergeSelected` 为 `true`（同来源）还是 `false`（跨来源），均在下方新增破坏性按钮：
  ```swift
  Button("删除所选高亮", role: .destructive) {
      let snapshot = vm.selectedHighlightIDs
      guard snapshot.count > 1 else { return }
      pendingBatchDeleteIDs = snapshot
  }
  .buttonStyle(.bordered)
  ```
- 在 `HighlightInspectorView.body` 的外层 `Group` 上挂载与 `HighlightListView` 文案与行为完全一致的 `.alert("删除所选高亮", ..., presenting: pendingBatchDeleteIDs)`（单条删除弹窗仍挂载在 `detailInspector` 上，二者位于不同视图层级，互不冲突；且即使外部刷新导致选区在弹窗期间变化，快照仍能确保正确取消或删除）。

---

## 4. 数据流与边界情况

1. **右键未选中项**：在已多选 `{A, B}` 时右键未选中项 `C`，SwiftUI `.contextMenu(forSelectionType:)` 传入 `selectedIDs = {C}`（`count == 1`），走单条菜单分支，不会误触发批量删除。
2. **确认弹窗期间选区变更**：弹窗通过 `presenting: pendingBatchDeleteIDs` 快照点击瞬间的集合；点击「删除」严格删除该快照集合，点击「取消」或关闭弹窗仅清空 `pendingBatchDeleteIDs`。
3. **跨来源多选**：在「全部高亮」「无批注」或标签视图中选中来自不同来源的多条高亮时，「合并所选高亮」保持禁用（列表右键）或提示不可合并（右侧详情栏），但「删除所选高亮」在两处入口均保持可用。
4. **删除筛选标签下全部高亮**：`cleanupOrphanTags` 删除孤立标签后，`vm.reload()` 自动将 `filter` 重置为 `.all`，避免空白失效视图。
5. **删除大批量高亮（> 500 条）**：`SQLiteHighlightRepository.deleteHighlights(ids:)` 按 500 条分块执行 `IN (...)`，不受 SQLite 参数数量上限影响，且全部处于同一事务内。

---

## 5. 测试与验证策略

### 5.1 存储层单元测试（`Tests/StorageTests/StorageCRUDTests.swift`）
- 新增 `batchDeleteHighlightsTransactionsFTSAndOrphanTags`：
  - 验证单次调用 `deleteHighlights(ids:)` 可同时删除来自同一来源及不同来源的多条高亮；
  - 验证未选中的高亮与所有关联来源记录均保留；
  - 验证 `highlights_fts` 中已删高亮的索引行被清除、未删高亮索引行保留；
  - 验证仅属于已删高亮的孤立标签被清理，同时被保留高亮引用的共享标签不受影响；
  - 验证空集合 `[]` 与包含不存在 `UUID()` 的集合均为安全幂等操作，不抛错。
- 新增 `batchDeleteHighlightsChunksOver500IDs`：
  - 插入 505 条高亮并一次性调用 `deleteHighlights(ids:)` 删除其中 503 条，验证跨分块边界全部删除、剩余 2 条与 FTS 索引完整保留。

### 5.2 ViewModel 层单元测试（`Tests/JustHighlightsUITests/LibraryViewModelAndBoardTests.swift`）
- 新增 `batchDeleteHighlightsUpdatesStateSelectionAndMutationOnce`：
  - 构造跨来源多条高亮并选中其中多条，调用 `vm.deleteHighlights(ids:)`；
  - 断言 `onMutation` 仅被调用 1 次、`vm.highlights` / `vm.counts` / `vm.sources` 计数准确更新、被删 ID 已从 `vm.selectedHighlightIDs` 移除（若仍有未删选中项则保留）。
- 新增 `batchDeleteHighlightsResetsRemovedTagFilterAndIgnoresEmptySet`：
  - 在 `.tag(tagID)` 筛选视图下批量删除该标签对应的全部高亮，断言 `vm.filter` 自动回退至 `.all` 且孤立标签从 `vm.tags` 消失；
  - 调用 `vm.deleteHighlights(ids: [])` 断言不触发 `onMutation`。
- 新增 `batchDeleteHighlightsSetsBannerNoticeOnFailure`：
  - 使用可注入删除失败错误的 `HighlightRepository` 桩，调用 `vm.deleteHighlights(ids:)`，断言 `vm.bannerNotice` 以 `"删除高亮失败："` 开头、未触发 `onMutation` 且选区保持不变。

### 5.3 构建与打包验证
- `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -strict-concurrency=complete` 全量通过且项目目标 0 警告。
- `./scripts/bundle-app.sh` 打包成功。
