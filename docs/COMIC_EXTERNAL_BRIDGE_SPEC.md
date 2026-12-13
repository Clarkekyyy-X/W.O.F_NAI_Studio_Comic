# W.O.F NAI Studio 漫画工作台 2.0 外部 Agent 桥接完整契约（v2.8.0-comic.2）

> 本文档为 `WOF_NAI_Studio_Comic` 漫画工作台全能力向外部 Agent（及内置 Pi Agent）开放的**唯一权威实现契约**。所有类名、枚举名、字段名、文件路径与测试门禁均基于当前仓库源码 100% 实查核对，实现方须严格按本契约落盘。

---

## 1. 现状架构侦察与核心设计决策

### 1.1 现有外部 Agent 桥接链路全貌（实查结论）

经核查全仓源码，W.O.F NAI Studio 的外部 Agent 桥接**并非独立 REST HTTP 服务**，而是基于同一本地回环认证 WebSocket 通道 + 标准 MCP stdio/CLI 适配器的统一架构：

1. **传输与认证层（Flutter）**：
   - `lib/core/krita/krita_bridge_server.dart`：`KritaBridgeServer` 绑定 `127.0.0.1:<ephemeral_port>`，仅接受路径 `/krita` 的 WebSocket Upgrade 请求，并原子写出发现文件 `%APPDATA%\nai-launcher\krita-bridge.json`（含 `port`、`pid`、`version: 1`、`secret`、`started_at`）。
   - `lib/core/krita/krita_bridge_protocol.dart`：首帧 `ping` 校验 `secret`、`version: 1` 与 `client: { kind: 'agent', name }`；认证通过后返回 `pong` 并声明能力 `capabilities: ['multi_client', 'guarded_set', 'raw_draft', 'agent_tools_v1']`。
   - `lib/presentation/providers/krita/krita_bridge_notifier.dart`：通过 `agentServiceFactory: (server) => NaiAgentExternalBridge(ref, server)` 将 `KritaAgentMessage`（`type: 'agent_request'`）分发到 `NaiAgentExternalBridge`。
2. **外部工具调度与权限层（Flutter）**：
   - `lib/presentation/providers/nai_agent/nai_agent_external_bridge.dart`：`NaiAgentExternalBridge` 处理 `guidance` / `session` / `end` / `cancel` / `skills` / `skill_read` / `call`。
   - 调用校验：
     - 工具名必须在 `lib/core/nai_agent/tool_catalog.dart` 的 `naiAgentToolNames` 白名单内（且排除 `read` / `write` / `edit` / `bash`）。
     - `studioMcpEnabled` 必须开启；权限分级由 `lib/core/nai_agent/external_access.dart` 的 `externalToolAccess(name, raw)` 判定（`read` / `edit` / `confirmation` / `danger`）。
     - **合规硬红线**：`ExternalToolAccess.confirmation`（直接触发 NAI 付费生图/云工具）在外部桥接中一律返回 `external_generation_disabled`。
     - 同一外部 session 同一时刻串行执行 1 个 `call`（`runtime.externalCalls.isNotEmpty` 返回 `busy`），完整审计写入 `ExternalAgentSession` 并在 `AgentBridgeIndicator` / Agent 侧栏可见。
   - 业务执行：`ref.read(naiAgentStudioFactoryProvider)(workspace, data, true, owner: ...).execute(name, raw, token)` -> `NaiAgentStudioTools.domainTools[name]`（定义于 `lib/core/nai_agent/studio_tools.dart` 与 `lib/presentation/providers/nai_agent/nai_agent_studio_provider.dart`）。
   - 图片输入/输出沙箱：
     - 输入复用 `studio.loadImage(params, cancellation)`：自动支持 `image_id`（`selected`、历史图 ID、`gallery:<ID>`、`online:<src>:<work>:<page>`、`wiki:...`、`explore:...`、`reference:...`、`draft:source|mask|vibe:i|precise:i`）或工作区相对路径 `path`（含 `.W.O.F/attachments/`、`.W.O.F/outputs/`），严格拦截路径穿越与 >64 MiB / >64 MP 文件。
     - 输出复用 `AgentWorkspaceFiles(workspace).export(...)`（`lib/data/services/nai_agent/agent_workspace_files.dart`）：安全落盘到 `<workspace>/.W.O.F/outputs/`，天然可被外部 Agent 直接读取或通过 `image_read(path=...)` 查看。
3. **Node / MCP 暴露层（仓库 `tool/nai_agent/` -> 打包后 `tools/nai-agent/`）**：
   - `tool/nai_agent/external-mcp.mjs`：同时提供 **MCP stdio Server**（JSON-RPC 2.0 `initialize` / `tools/list` / `tools/call` / `resources/list` / `resources/read`）与 **CLI 模式**（`--list`、`--schema TOOL`、`--call TOOL --args JSON|FILE --session-file FILE`）。
   - `tool/nai_agent/lib/external-bridge.mjs`：`ExternalBridge` 自动读取 `krita-bridge.json`，建连 `ws://127.0.0.1:<port>/krita`，维护 `session_id` 并通过 `agent_request(operation: 'call')` 透传所有工具调用。
   - `tool/nai_agent/lib/domain-tools.mjs` + `tool/nai_agent/lib/studio-tools.mjs`：所有业务工具的 TypeBox Schema 单一事实来源，**外部 MCP（`external-mcp.mjs`）与内置 Pi Agent（`host.mjs`）共享同一份注册表**。

### 1.2 核心架构决策：零新增端口，全面接入 `agent_tools_v1`

**结论**：所有漫画工作台桥接能力直接接入现有 `KritaBridgeServer` -> `NaiAgentExternalBridge` -> `NaiAgentStudioTools.domainTools` + `external-mcp.mjs` 统一链路，**不另起独立 HTTP 端口**。

理由：
1. 100% 复用现有 `krita-bridge.json` 发现机制、`secret` 认证、`studioMcpEnabled` 总开关、`permissionMode`（`auto`/`ask`/`readonly`/`bypass`）用户审批流、断连取消（`NaiAgentCancellation`）与审计日志。
2. 100% 复用 `studio.loadImage`（可一键将 W.O.F 本地画廊 `gallery:<ID>`、主画布历史图 `selected`、在线画廊图、参考库图直接装入漫画分镜格或作为自定义贴纸/参考图！）。
3. 一次接入同时赋能 **外部 MCP Agent**（Claude Code / Codex / Cursor / Antigravity 等经 `external-mcp.mjs`）、**CLI 脚本调用**（`external-mcp.mjs --call`）以及 **W.O.F 内置 Pi Agent**（codemode `mcp__nai_studio__comic_*`）。

### 1.3 仓库既有自动化测试强约束（实现前必读）

以下 6 处既有测试会在新增工具时强校验，相关文件已纳入所有权边界表同步更新：

1. `tool/nai_agent/test/domain-tools.test.mjs` L8–14：Dart `naiAgentToolNames` 与 Node `domainTools`（含内置工具）名称集合必须**逐字 100% 一致**。
2. `tool/nai_agent/test/domain-tools.test.mjs` L138–144：每个工具 `description.length <= 600`；JSON Schema 严禁出现 `"anyOf":[{"type":"string","const"`（枚举一律使用 `E([...])` helper）。
3. `tool/nai_agent/test/skills.test.mjs` L20–34：`domainTools` 中的每个工具名都必须以反引号 `` `<name>` `` 出现在 `tool/nai_agent/skills/nai-studio/SKILL.md` 中；`skills/nai-studio/references/` 下所有文件必须与 `SKILL.md` 链接一一对应（不能漏链或死链）。
4. `test/core/nai_agent/external_access_test.dart` L27–68：跨语言权限一致性测试——通过 `tool/nai_agent/test/fixture-external-permissions.mjs` 对比 Dart `external_access.dart` 与 Node `tool/nai_agent/lib/extensions/permissions.mjs`，对每个工具 × 每个测试 action 必须返回完全一致的权限等级（`read`/`edit`/`confirmation`/`danger`）。
5. `tool/nai_agent/test/external-mcp.test.mjs` L35 & L53：硬编码工具总数 `25 -> 34`（业务工具）与 `27 -> 36`（含 `studio_session`、`studio_skills`）。
6. `test/presentation/providers/nai_agent/external_bridge_test.dart` L794：硬编码 `expect(tools, hasLength(27))` -> 更新为 `36`。

---

## 2. 漫画工作台 2.0 真实能力与数据模型全量盘点

| 模块 | 权威源码文件 | 精确模型 / 能力与数量 |
|---|---|---|
| 枚举定义 | `lib/data/models/comic/comic_enums.dart` | `ComicViewMode` (`overview`, `pageEdit`)；`ComicLayoutType` (`portrait` 896×1280, `landscape` 1280×896, `spreadPortrait` 2560×896, `spreadLandscape` 1280×1792)；`ComicReadingDirection` (`rtl`, `ltr`)；`ComicPanelType` (`normal`, `overlay`)；`ComicLayerKind` (`panel`, `overlay`, `bubble`, `text`, `sticker`, `drawing`)；`ComicElementKind` (`bubble`, `text`, `sticker`)；`ComicWritingMode` (`horizontalTb` / `horizontal-tb`, `verticalRl` / `vertical-rl`)；`ComicImageFit` (`cover`, `contain`)；`ComicTemplateCategory` (11 分类: `custom` + 10 内置)；`ComicTool` (11 工具)；`ComicSpeechBubblePreset` (**21 种气泡预设**) |
| 页面/画框/元素/笔迹 | `lib/data/models/comic/comic_page_models.dart` | `ComicProject` (`id`, `title`, `readingDirection`, `defaultSinglePageWidth`, `defaultSinglePageHeight`, `pages`, `activePageId`, `createdAt`, `updatedAt`)；`ComicPage` (`id`, `title`, `layout`, `width`, `height`, `order`, `readingDirection`, `splitSpreadOnExport`, `backgroundColorValue`, `canvasPosition`, `layers`, `panels`, `elements`, `strokes`, `fonts`)；`ComicLayer` (`id`, `name`, `kind`, `visible`, `locked`, `opacity`, `order`)；`ComicPanel` (`id`, `name`, `type`, `layerId`, `order`, `section`, `points`, `initialPoints`, `borderWidth`, `borderColorValue`, `imagePath`, `imageNaturalWidth`, `imageNaturalHeight`, `imageHistoryPaths`, `imageOffset`, `imageScale`, `imageRotationDeg`, `genConfig`, `sourceTemplateId`)；`ComicElement` (气泡/文字/贴纸统一模型，含仿射变形 `x/y/width/height/rotationDeg/skewXDeg/skewYDeg/flipX/flipY/opacity/featherPx/cropMask`、完整排字 `text/fontFamily/fontSize/fontWeightValue/bold/italic/slantDeg/letterSpacing/lineHeight/scaleX/textAlign/writingMode/textColorValue/textStrokeColorValue/textStrokeWidth/glowEnabled/glowColorValue/glowBlurRadius/glowOffsetX/glowOffsetY/textBgColorValue/jitterAmount/tateChuYoko`、贴纸 `stickerId/stickerAssetPath/stickerIsBuiltin/blendMode/tintColorValue/tileable/tileScale`、气泡 `SpeechBubbleSpec` 含 `preset/customContours/tailTip/tailRootA/tailRootB/showSpeedLines/fillColorValue/hasFill/strokeColorValue/strokeWidth`)；`ComicStroke` (`id`, `layerId`, `order`, `points`, `isEraser`, `colorValue`, `strokeWidth`, `opacity`) |
| 分镜独立生图配置 | `lib/data/models/comic/comic_panel_gen_config.dart` | `ComicPanelGenConfig`：`imageParams` (`ImageParams`)、`characterConfig` (`CharacterPromptConfig`: `globalAiChoice`, `characters`)、`qualityPresetMode` / `ucPresetMode` (`PromptPresetMode`: `naiDefault`/`none`/`custom`/`naiLight`)、`img2imgEnabled`、`sourceImagePath`、`maskImagePath`、`vibeReferences` (`ComicVibeRefEntry`)、`preciseReferences` (`ComicPreciseRefEntry`, `PreciseRefType`: `character`/`style`/`characterAndStyle`/`outfit`)、`lastGeneratedSeed`、`batchCount` (1..8) |
| 几何与模板引擎 | `lib/core/comic/comic_geometry.dart`, `comic_templates.dart`, `comic_resolution.dart`, `comic_overview_layout.dart` | **168 套内置分镜模板** (`builtinComicTemplates`) + 用户自定义模板与 `ComicTemplateOverrides` (`user-data/comic_templates/`)；多边形裁剪/折线切割 (`splitComicPanel`)、顶点/边/旋转变换、21 气泡贝塞尔轮廓 (`comicBalloonContours`/`splitComicBalloonCurve`/`moveComicBalloonPoint`)、对数比例分辨率推荐 (`recommendPanelResolution`)、总览网格布局 (`computeComicOverviewLayout`) |
| 字体与文字预设库 | `lib/data/services/comic/comic_font_repository.dart`, `assets/comic_fonts/` | **16 族 / 20 个随包字体文件** (`fonts_manifest.json`) + 4 族 WOF 原生字体 (`HarmonyOS Sans SC`/`Geist`/`Geist Mono`/`Geist Pixel Line`) + `GoogleFontPresets` + 动态扫描 `user-data/comic_fonts/` + 系统字体；**16 套内置一键文字样式预设** (`text_style_presets.json`) + 用户自定义样式预设 (`custom_text_presets.json`) |
| 贴纸库 | `lib/data/services/comic/comic_sticker_repository.dart`, `assets/comic_stickers/manifest.json` | **157 枚内置 PNG 贴纸（其中 97 枚带伴生 SVG）**，分 3 大区（`01_manga_general` 50 枚、`02_manga_monochrome` 46 枚、`03_mature_effects` 61 枚）16 个二级分类 + `custom` 用户自定义热扫描区 (`user-data/comic_stickers/custom/`) + 收藏/最近使用 (`user_prefs.json`) + 外部素材站推荐 (`external_sources.json`) |
| 调色系统 | `lib/presentation/ui/comic/comic_color_picker.dart`, `comic_page_render_engine.dart` | **注意**：漫画工作台 2.0 的调色并非画框 LUT/亮度对比度滤镜，而是完整的 ARGB/HEX 颜色与贴纸混合渲染体系——涵盖 8 色漫画预设盘 (`ComicColorPresets.mangaPalette`)、24 最近使用色 (`StorageKeys.comicWorkspaceRecentColors`)、页面纸色、分镜边框色、气泡填充/描边色、文字填充/描边/柔光白晕投影/底衬色、贴纸 `tintColorValue` (`BlendMode.srcIn` 保留 Alpha 通道任意染色) + `blendMode` + `featherPx` + `opacity`、手绘画笔色、以及画布任意坐标吸管取色 |
| 渲染与离屏导出 | `lib/core/comic/comic_page_render_engine.dart`, `lib/data/services/comic/comic_export_service.dart` | `ComicExportService` 直接复用 `ComicPageRenderEngine.paintPage` 在 `ui.PictureRecorder` 离屏 1:1 光栅化，支持单页 PNG（任意倍率 `scale`、自动 RTL/LTR 跨页拆分）、整本图片 ZIP、可编辑 `.wofcomic.zip` 工程归档导入导出。**零依赖画布 Widget 挂载** |
| 状态与持久化 | `lib/presentation/providers/comic/comic_workspace_provider.dart`, `comic_project_repository.dart` | 全局 `NotifierProvider` (`comicWorkspaceProvider`，非 `autoDispose`)；50 步 Undo/Redo 栈；原子 `.tmp` 落盘到 `user-data/comic_projects/<projectId>/project.json`；细粒度切片 Provider 供三栏 UI 响应式监听 |

---

## 3. Flutter Bridge 服务端协议、权限与状态热刷新契约

### 3.1 线协议契约（复用 `KritaBridgeServer` WebSocket）

外部客户端通过 `%APPDATA%\nai-launcher\krita-bridge.json` 发现本地端点并连接 `ws://127.0.0.1:<port>/krita`：

1. **握手认证**：
   - 请求：`{"type":"ping","version":1,"secret":"<secret>","client":{"kind":"agent","name":"<clientName>"}}`
   - 响应：`{"type":"pong","version":1,"capabilities":["multi_client","guarded_set","raw_draft","agent_tools_v1"],"client_id":"client-1"}`
2. **开启/恢复会话**：
   - 请求：`{"type":"agent_request","id":"<uuid>","payload":{"operation":"session","session_id":"<opt>","workspace_id":"<opt>","summary":"<task>"}}`
   - 响应：`{"type":"agent_result","id":"<uuid>","result":{"session_id":"...","workspace_id":"...","client":"...","connected":true,"tools":[...含9个comic_*工具...],"guidance":{...}}}`
3. **调用任意 `comic_*` 工具**：
   - 请求：
     ```json
     {
       "type": "agent_request",
       "id": "<call-uuid>",
       "payload": {
         "operation": "call",
         "session_id": "<session-id>",
         "name": "comic_panel",
         "arguments": { "action": "add_rect", "x": 40, "y": 40, "width": 400, "height": 500 }
       }
     }
     ```
   - 成功响应：
     ```json
     {
       "type": "agent_result",
       "id": "<call-uuid>",
       "result": {
         "content": [
           { "type": "text", "text": "{\"ok\":true,...}" }
         ],
         "details": { "ok": true, "...": "..." }
       }
     }
     ```
     （`comic_export` 启用 `include_image: true` 时，`content` 额外附带 `{"type":"image","mimeType":"image/png","data":"<base64>"}`。）
   - 业务错误响应（由 `NaiAgentExternalBridge` 包装）：
     ```json
     {
       "type": "agent_result",
       "id": "<call-uuid>",
       "result": {
         "isError": true,
         "content": [{ "type": "text", "text": "{\"code\":\"panel_missing\",\"message\":\"...\"}" }],
         "details": { "code": "panel_missing", "message": "..." }
       }
     }
     ```
   - 桥接/协议级错误响应：`{"type":"error","id":"<call-uuid>","code":"<error_code>","message":"..."}`

**统一漫画工具错误码（`NaiAgentToolError.code`）**：

| 错误码 | 含义 |
|---|---|
| `invalid_comic_args` | 缺少必填参数、action 不存在、类型/范围不合法或含未声明字段 |
| `project_missing` | 未指定/未找到目标漫画工程 |
| `page_missing` | 未找到目标漫画页（或删除最后一页被拒） |
| `layer_missing` | 未找到目标图层 |
| `layer_locked` | 目标图层已隐藏或锁定，禁止写入 |
| `layer_not_empty` | 图层非空且未显式传入 `force: true`（或试图删除最后唯一图层） |
| `panel_missing` | 未找到目标分镜格 |
| `invalid_geometry` | 多边形少于 3 点、自交、过小（<12px）或切割路径无效 |
| `element_missing` | 未找到目标元素（气泡/文字/贴纸）或元素类型不匹配 |
| `stroke_missing` | 未找到目标手绘笔迹 |
| `template_missing` | 未找到指定内置或自定义分镜模板 |
| `sticker_missing` | 未找到指定内置或自定义贴纸 |
| `font_missing` | 未找到指定字体或自定义字体文件无效 |
| `preset_missing` | 未找到指定文字样式预设（或试图删除内置预设） |
| `invalid_color` | 颜色值格式错误（须 `#RRGGBB` / `#RRGGBBAA` 或 ARGB 32-bit int） |
| `export_failed` | 离屏渲染、编码或 ZIP 打包失败 |
| `batch_step_failed` | `comic_batch` 执行中某步骤失败（附带 `step_index`、`completed_steps`） |
| `busy` / `cancelled` / `closed` / `readonly` / `denied` | 复用 W.O.F 现有桥接状态错误码 |

### 3.2 后台冷启动安全与 UI 实时热刷新工程规范（核心要点）

即使当前 App 停留在主生图页、画廊页或设置页（`ComicWorkspacePage` 尚未打开过），外部 Agent 调用任何 `comic_*` 工具都必须安全执行、持久落盘，且在用户已停留在或后续切换到漫画工作台时**实时热刷新且零状态冲突**：

1. **并发安全冷初始化（`ensureInitialized` / `ensureLoaded`）**：
   - 在 `ComicWorkspaceNotifier` 新增 `Future<void> ensureInitialized()`：持有 `_initFuture`，若 `state.isInitialized` 立即返回；若已在初始化中则共享等待 `_initFuture`；冷启动时执行 `initialize()` 后立即读取 `StorageKeys.comicWorkspaceLastProjectId`（与 `ComicWorkspacePage._bootstrapWorkspace()` 保持完全一致，若存在且有效则打开该最近工程）。
   - 在 `ComicFontNotifier` 与 `ComicStickerNotifier` 各自新增 `Future<void> ensureLoaded()`：持有 `_loadFuture`，确保异步加载（含 `FontLoader` 动态注册自定义字体）完成后再返回。
   - **硬规则**：`comic_export` 与 `comic_color(action='sample_pixel')` 在离屏渲染前必须先 `await ref.read(comicFontProvider.notifier).ensureLoaded()`，确保自定义字体已注册到 Flutter 引擎，杜绝回退字体。
2. **禁止旁路写盘，全部经由全局 Riverpod Notifier 变更**：
   - `NaiAgentComicBinding` 所有写操作必须调用 `ref.read(comicWorkspaceProvider.notifier)`（及 `comicFontProvider.notifier` / `comicStickerProvider.notifier`），严禁绕过 Notifier 直接改写 `project.json`。
   - 效果：
     - 若用户正停留在 `ComicWorkspacePage`，Riverpod 状态更新自动驱动 `ComicCanvasView`、`ComicRightDrawer`、`ComicPanelEditorWiring` 下一帧热刷新；
     - 写入分镜图 / 贴纸后递增 `assetRevision`，触发 `ComicWorkspacePage._prefetchImagesIfNeeded` 自动解码并上屏；
     - 所有画布编辑自然纳入 50 步 Undo/Redo 栈，用户可随时 `Ctrl+Z` 撤回 Agent 修改。
3. **防止切页回跳旧工程**：
   - 当外部 Agent 通过 `comic_project` 执行 `create` / `open` / `import_zip` / `delete_project` 切换了当前工程时，`NaiAgentComicBinding` 必须同步写入 `LocalStorageService().setSetting<String>(StorageKeys.comicWorkspaceLastProjectId, project.id)`，防止用户稍后首次切进漫画工作台时被 `_bootstrapWorkspace()` 切回旧工程。
4. **写后立即刷盘（零防抖丢失）**：
   - 每次写操作（或 `comic_batch` 全部步骤完成）结束前必须 `await wsNotifier.saveNow()`，确保工具返回时磁盘 `project.json` 与 `index.json` 已原子落盘完毕。
5. **拖拽临时态保护**：
   - 若用户恰好正在拖拽画布（`state.ephemeralPage != null`），外部写工具应先检测并在返回错误 `busy`（或调用前检查 `ephemeralPage == null`）避免覆盖用户进行中的手势。
6. **`studio_context` 轻量化集成（无副作用）**：
   - 在 `lib/presentation/providers/nai_agent/nai_agent_studio_provider.dart` 的 `readSummary` 中，仅在 `ref.exists(comicWorkspaceProvider)` 时附带只读 `comic` 摘要对象（不触发 `initialize()`）：
     ```json
     "comic": {
       "initialized": true,
       "project_id": "...",
       "project_title": "...",
       "page_count": 3,
       "active_page_id": "...",
       "view_mode": "pageEdit"
     }
     ```

### 3.3 跨语言权限分级矩阵（Dart `external_access.dart` ↔ Node `permissions.mjs` 100% 对齐）

> **重要防坑**：`external_access.dart` 与 `permissions.mjs` 均以正则 `(?:^|_)(?:delete|delete_empty|move|move_file|remove)(?:$|_)` 自动判定 `danger`。因此所有非破坏性几何/排序操作**严禁使用 `move` 作为 action 单词**（改用 `set_page_position` / `transform` / `set_vertex` / `offset_edge` / `set_bubble_node` / `reorder` / `assign_template_category`），仅真正删除动作使用 `delete_*` / `remove_*`。

以下 9 个工具在 Dart 与 Node 两侧的权限配置必须**逐字一致**：

| 工具名 | `read`（`actions` / `readActions` 白名单） | `edit`（默认，需进入 `permissions.mjs` 的 `edits` 集） | `danger`（自动由 `delete`/`remove` 正则命中） |
|---|---|---|---|
| `comic_state` | `summary`, `read_project`, `read_page`, `read_panel`, `read_element`, `read_overview`, `list_projects`, `generation_status` | `set_view`, `select`, `undo`, `redo`, `save` | *(无)* |
| `comic_project` | `list`, `read` | `create`, `open`, `update`, `import_zip`, `add_page`, `duplicate_page`, `update_page`, `select_page`, `reorder_page`, `set_page_position`, `reset_overview_positions`, `apply_template`, `replace_with_template`, `add_template_overlay` | `delete_project`, `delete_page` |
| `comic_layer` | `list` | `create`, `update`, `select`, `reorder`, `merge_down`, `add_stroke`, `update_stroke` | `delete_layer`, `delete_stroke` |
| `comic_panel` | `list`, `read`, `recommend_resolution` | `add_rect`, `add_polygon`, `update`, `transform`, `set_vertex`, `offset_edge`, `split`, `convert_type`, `duplicate`, `reorder`, `set_image`, `fit_image`, `transform_image`, `select_history_image`, `clear_image`, `update_gen_config`, `set_ref_image`, `add_vibe`, `add_precise_ref`, `clear_refs` | `delete_panel`, `remove_vibe`, `remove_precise_ref` |
| `comic_element` | `list`, `read` | `add_bubble`, `add_text`, `add_sticker`, `update`, `update_bubble_tail`, `update_bubble_contours`, `split_bubble_curve`, `set_bubble_node`, `reset_bubble_contours`, `apply_text_preset`, `duplicate`, `reorder`, `set_layer` | `delete_element` |
| `comic_color` | `palette`, `sample_pixel` | `apply`, `batch_recolor`, `record_recent`, `set_brush` | *(无)* |
| `comic_assets` | `templates`, `template_detail`, `template_categories`, `fonts`, `text_presets`, `bubble_presets`, `stickers`, `sticker_packs`, `external_sources` | `save_page_as_template`, `overwrite_template`, `rename_template`, `toggle_template_favorite`, `toggle_template_hidden`, `assign_template_category`, `reorder_template`, `create_template_category`, `rename_template_category`, `export_templates`, `import_templates`, `reset_template_overrides`, `refresh_fonts`, `import_font`, `save_text_preset`, `refresh_stickers`, `import_sticker`, `toggle_sticker_favorite`, `set_show_mature` | `delete_template`, `delete_template_category`, `delete_custom_font`, `delete_text_preset`, `delete_custom_sticker` |
| `comic_export` | `preview_page` | `export_page_png`, `export_all_zip`, `export_project_zip`, `save_panel_to_gallery` | *(无)* |
| `comic_batch` | *(无)* | `execute` | *(禁止在 batch 内执行任何 `delete_*`/`remove_*` 危险操作，服务端校验拦截并报 `invalid_comic_args`)* |

> **合规说明**：漫画工作台内付费 NAI 生图（`ComicGenerationOrchestrator.generatePanel` / `generateAllPanelsInActivePage`）不开放外部自动触发；外部 Agent 可完整编辑每个分镜的 `genConfig`（提示词、多角色、模型、采样器、种子、推荐分辨率、图生图/Vibe/PreciseRef 参考图）并查看 `generation_status`，实际消耗 Anlas 的生图由用户在 Studio 界面点击触发，完全遵守 W.O.F 上游 `external_generation_disabled` 策略。

### 3.4 统一颜色格式与坐标规范

1. **颜色输入/输出规范**：
   - **输入**：接受 CSS Hex 字符串 `#RRGGBB`（不透明，alpha=0xFF）或 `#RRGGBBAA`（含透明通道，与 `ComicColorPresets.tryParseHex` 一致），或 32 位 ARGB 整数（如 `0xFF111111` / `4279308561`）。可清除色字段（`tint_color`、`text_bg_color`）传 `null` 清除。
   - **输出**：颜色字段统一返回规范 `#RRGGBB`（当 alpha==255）或 `#RRGGBBAA`（当 alpha<255）字符串，且在详细读取/色板返回中可同步附带整数 `argb`。
2. **坐标系规范**：
   - **页面像素坐标**：原点在页面左上角 `(0, 0)`，右下角 `(page.width, page.height)`。`ComicPanel.points`、`ComicPanel.imageOffset`、`ComicElement.{x,y,width,height}`、`ComicStroke.points` 均使用此坐标系。
   - **气泡局部归一化坐标**：`SpeechBubbleSpec.{customContours, tailTip, tailRootA, tailRootB}` 使用 `0..100` 空间（对应气泡元素自身的宽和高）。
   - **裁剪蒙版坐标**：`ComicElement.cropMask` 使用 `0..1` 空间（默认四角 `[(0,0),(1,0),(1,1),(0,1)]`）。
   - **模板坐标**：`ComicTemplatePanel.points` 使用 `0..1` 空间。
   - **页面目标寻址**：所有作用于页面的工具均接受可选 `page_id`（省略时默认操作当前活跃页 `project.activePage`；若指定非当前页，在 Notifier 内部先精准切换或按页更新，并保证返回最新快照）。

### 3.5 `ComicWorkspaceNotifier` / Service 最小增量方法清单（供 `@flutter-bridge` 落地）

为让 `NaiAgentComicBinding` 100% 走 Notifier 管道（自动享受 Undo/Redo 与热刷新），在现有类上仅做以下纯增量补充（不破坏任何现有签名）：

1. **`ComicWorkspaceNotifier`**（`lib/presentation/providers/comic/comic_workspace_provider.dart`）：
   - `Future<void> ensureInitialized()`（并发安全初始化 + 恢复 `StorageKeys.comicWorkspaceLastProjectId`）
   - `Future<void> updateProjectSettings({String? title, ComicReadingDirection? readingDirection, int? defaultSinglePageWidth, int? defaultSinglePageHeight})`
   - `void updatePageProperties(String pageId, {String? title, int? backgroundColorValue, bool? splitSpreadOnExport, ComicReadingDirection? readingDirection, Offset? canvasPosition, bool clearCanvasPosition = false})`
   - `ComicLayer? addLayerReturning(String name, {ComicLayerKind kind = ComicLayerKind.drawing})`（或让 `addLayer` 返回 `ComicLayer?`）
   - `void updateLayer(String layerId, {String? name, ComicLayerKind? kind, bool? visible, bool? locked, double? opacity})`
   - `void reorderLayerTo(String layerId, int targetIndex)`
   - `bool deleteLayer(String layerId, {bool force = false})`（`force == false` 等价 `deleteEmptyLayer`；`force == true` 同时移除该层内元素/分镜/笔迹并记入单步 Undo）
   - `ComicPanel? addPolygonPanel(List<Offset> points, {bool isOverlay = false, String? name, String? layerId, double? borderWidth, int? borderColorValue})`
   - `ComicPanel? updatePanel(String panelId, ComicPanel Function(ComicPanel current) updater, {bool coalesceUndo = false})`
   - `bool deletePanel(String panelId)`（同步清理对应 `ComicPanelPillScopes`）
   - `bool deleteElement(String elementId)`
   - `ComicElement? duplicateElementById(String elementId, {Offset delta = const Offset(20, 20)})`
   - `ComicPanel? duplicatePanelById(String panelId, {Offset delta = const Offset(20, 20)})`
   - `ComicStroke? addCustomStroke({required List<Offset> points, String? layerId, bool isEraser = false, int? colorValue, double? strokeWidth, double opacity = 1.0})`
   - `ComicStroke? updateStroke(String strokeId, ComicStroke Function(ComicStroke current) updater)`
   - `bool deleteStroke(String strokeId)`
   - `void setItemOrderInLayer({required String kind, required String id, double? order, int? delta})`（支持按精确 `order` 或相对 `delta` 调整 panel/element/stroke 的层内 z-order）
   - `void moveItemToLayer({required String kind, required String id, required String targetLayerId})`（调整元素/分镜/笔迹所属图层）
2. **`ComicFontNotifier`**（`lib/presentation/providers/comic/comic_font_provider.dart`）：
   - `Future<void> ensureLoaded()`
3. **`ComicStickerNotifier`**（`lib/presentation/providers/comic/comic_sticker_provider.dart`）：
   - `Future<void> ensureLoaded()`
4. **`ComicExportService`**（`lib/data/services/comic/comic_export_service.dart`）：
   - `Future<List<({int x, int y, int argb, int r, int g, int b, int a})>> samplePagePixels(String projectId, ComicPage page, List<Offset> points)`：录制 1 次整页 `ui.Picture`，对每个点通过 1×1 平移切片 `toImage(1, 1)` + `rawRgba` 取 4 字节，零整页 RGBA 内存开销，并在 `finally` 释放所有原生 `ui.Picture` / `ui.Image`。

---

## 4. 外部 Agent MCP 工具全量契约（9 个 `comic_*` 工具）

> **设计原则**：
> - 9 个高内聚工具覆盖 100% 漫画工作台能力，无工具爆炸。
> - 每个工具的 `inputSchema` 为单层扁平 `Type.Object`（避免顶层 `anyOf`/`allOf`），所有枚举使用 `E([...])` helper（严格满足 `domain-tools.test.mjs` L138–144）。
> - 每个工具的 `description` 严格控制在 **<= 550 字符**（低于 600 字符测试红线），详细参数示例沉淀在 `tool/nai_agent/skills/nai-studio/references/comic.md`。
> - 工具名总计：原有 25 业务工具 + 9 个 `comic_*` 工具 = **34 个业务工具**；`external-mcp.mjs --list` 总计 34 + 2 (`studio_session`, `studio_skills`) = **36 个工具**；Dart `naiAgentToolNames` 总计 29 + 9 = **38 个名称**。

---

### 工具 1：`comic_state`（状态读取、视图选区与撤回重做）

- **Description**（≤600 chars）：
  `Read Comic Workbench state (projects, active project/page/panel/element/overview layout, generation status), control view mode/selection/tool settings, save now, or undo/redo (50-step stack). Auto-initializes the Comic Workbench even when Studio is on another page. See references/comic.md.`
- **Actions**：
  - Read：`summary` | `list_projects` | `read_project` | `read_page` | `read_panel` | `read_element` | `read_overview` | `generation_status`
  - Edit：`set_view` | `select` | `undo` | `redo` | `save`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - `project_id` *(optional string)*: 用于 `read_project`（省略为当前工程）
  - `page_id` *(optional string)*: 用于 `read_page` / `read_panel` / `read_element` / `set_view`（省略为当前活跃页）
  - `panel_id` *(optional string)*: 用于 `read_panel` / `select`
  - `element_id` *(optional string)*: 用于 `read_element` / `select`
  - `stroke_id` *(optional string)*: 用于 `select`
  - `layer_id` *(optional string)*: 用于 `select`
  - `include_gen_config` *(optional boolean, default false)*: `read_page` / `read_project` 是否展开每个分镜完整 `genConfig`（控制返回体积）
  - `view_mode` *(optional enum: `'overview' | 'pageEdit'`)*: 用于 `set_view`
  - `overview_columns` *(optional integer 4..12)*: 用于 `set_view`
  - `active_tool` *(optional enum: `'select' | 'cut' | 'rectangle' | 'overlay' | 'bubble' | 'text' | 'sticker' | 'brush' | 'eraser' | 'hand' | 'zoom'`)*: 用于 `set_view`
  - `active_section` *(optional integer 0..1)*: 用于 `set_view`
  - `cut_gutter` *(optional number 0..48)*: 用于 `set_view`
  - `mirror_template_for_rtl` *(optional boolean)*: 用于 `set_view`
  - `clear_selection` *(optional boolean)*: 用于 `select`
  - `steps` *(optional integer 1..50, default 1)*: 用于 `undo` / `redo` 连续步数
- **核心返回字段**：
  - `summary`: `{ initialized, project_id, project_title, reading_direction, default_single_page_size, page_count, active_page_id, view_mode, overview_columns, active_section, active_layer_id, active_tool, selected_panel_id, selected_element_id, selected_stroke_id, cut_gutter, brush_width, brush_color, mirror_template_for_rtl, can_undo, can_redo, undo_depth, redo_depth, is_dirty, asset_revision, pages: [{id, title, order, layout, width, height, panel_count, element_count, stroke_count, layer_count}] }`
  - `read_page`: 完整页面结构（`id`, `title`, `layout`, `width`, `height`, `order`, `reading_direction`, `split_spread_on_export`, `background_color`, `canvas_position`, `layers`, `panels`（含 `bounds`, `image_path`, `image_natural_size`, `image_offset`, `image_scale`, `image_rotation_deg`, `image_history_paths`, `has_configured_task`, 可选 `gen_config`）, `elements`, `strokes`）
  - `read_overview`: `computeComicOverviewLayout` 计算后的 `columns_per_row`, `row_count`, `content_bounds`, `add_card_rect`, `slots: [{page_id, page_index, rect, grid_rect, is_custom_positioned, row, col}]`
  - `generation_status`: `ComicGenerationState` 字段（`status`, `is_running`, `queue_index`, `queue_total`, `completed_count`, `cooldown_remaining_seconds`, `save_copy_to_main_gallery`, `last_error`, `active_task`）

---

### 工具 2：`comic_project`（工程与分页全生命周期 + 模板套用）

- **Description**（≤600 chars）：
  `Manage comic projects and pages: create/open/rename/update/delete/import_zip projects; add/duplicate/update/select/reorder/delete pages; resize pages, change layout (portrait/landscape/spreadPortrait/spreadLandscape), background color, reading direction, split-spread export, overview canvas positions; apply/replace/overlay page templates. See references/comic.md.`
- **Actions**：
  - Read：`list` | `read`
  - Edit：`create` | `open` | `update` | `import_zip` | `add_page` | `duplicate_page` | `update_page` | `select_page` | `reorder_page` | `set_page_position` | `reset_overview_positions` | `apply_template` | `replace_with_template` | `add_template_overlay`
  - Danger：`delete_project` | `delete_page`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - `project_id` *(optional string)*: 用于 `read` / `open` / `delete_project`
  - `title` *(optional string, maxLength 200)*: 工程标题或页面标题
  - `reading_direction` *(optional enum: `'rtl' | 'ltr'`)*
  - `layout` *(optional enum: `'portrait' | 'landscape' | 'spreadPortrait' | 'spreadLandscape'`)*
  - `width` *(optional integer 64..16384)*: 页面宽度或 `defaultSinglePageWidth`
  - `height` *(optional integer 64..16384)*: 页面高度或 `defaultSinglePageHeight`
  - `template_id` *(optional string)*: 内置（168 套之一）或自定义模板 ID（如 `'blank'`, `'hero-top'`, `'yonkoma-classic'`）
  - `page_id` *(optional string)*: 目标页 ID（省略为当前页）
  - `insert_index` *(optional integer >= 0)*: `add_page`（配模板）或 `reorder_page` 的 0-based 目标索引
  - `delta` *(optional integer)*: `reorder_page` 相对位移（如 `-1` / `+1`）
  - `background_color` *(optional string or integer)*: 页面纸张底色（`#RRGGBB` / `#RRGGBBAA`）
  - `split_spread_on_export` *(optional boolean)*: 双页导出是否按读向自动拆分为 2 张
  - `x` / `y` *(optional number)*: `set_page_position` 或 `add_page` 的总览世界坐标
  - `clear_position` *(optional boolean)*: `set_page_position` / `update_page` 清除自定义总览坐标回网格
  - `gutter` *(optional number 0..48)*: `apply_template` 沟槽宽度覆盖
  - `mirror_for_rtl` *(optional boolean)*: 是否水平镜像模板
  - `section` *(optional integer -1..1)*: 双页版式目标半页（`-1` 整页，`0` 左/上，`1` 右/下）
  - `path` *(optional string)*: `import_zip` 工作区相对 `.wofcomic.zip` 路径
- **核心返回**：返回操作后的 `project_summary` / `page` / `replace_result`（含 `migrated_count`, `overflow_overlay_count`, `new_panel_count`）/ `overlay_layer`（含新建叠层与叠加格 ID 列表）。

---

### 工具 3：`comic_layer`（图层管理与手绘/橡皮笔迹）

- **Description**（≤600 chars）：
  `Manage comic page layers and hand-drawn strokes: list/create/update/select/reorder/merge_down/delete_layer (name, kind, visible, locked, opacity 0-1); add/update/delete freehand brush or non-destructive eraser strokes with custom points, color, width and opacity. See references/comic.md.`
- **Actions**：
  - Read：`list`
  - Edit：`create` | `update` | `select` | `reorder` | `merge_down` | `add_stroke` | `update_stroke`
  - Danger：`delete_layer` | `delete_stroke`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - `page_id` *(optional string)*
  - `layer_id` *(optional string)*
  - `name` *(optional string, maxLength 120)*
  - `kind` *(optional enum: `'panel' | 'overlay' | 'bubble' | 'text' | 'sticker' | 'drawing'`)*
  - `visible` *(optional boolean)*
  - `locked` *(optional boolean)*
  - `opacity` *(optional number 0..1)*
  - `target_index` *(optional integer >= 0)*: `reorder` 目标位置（0=最底）
  - `direction` *(optional integer)*: `reorder` 相对方向（`-1` 向下，`+1` 向上）
  - `force` *(optional boolean, default false)*: `delete_layer` 当图层非空时是否强制删除其内元素
  - `stroke_id` *(optional string)*
  - `points` *(optional array of `{x: number, y: number}`, minItems 1, maxItems 2000)*: 笔迹点列
  - `is_eraser` *(optional boolean, default false)*
  - `color` *(optional string or integer)*: 笔迹颜色
  - `stroke_width` *(optional number 1..128)*
  - `order` *(optional number)*: 层内 z-order

---

### 工具 4：`comic_panel`（分镜格几何、图片构图与独立生图参数）

- **Description**（≤600 chars）：
  `Full panel control: add rectangle/polygon/overlay panels, update geometry/vertices/edges/transform/border/layer/z-order, split along line or polyline, convert normal<->overlay, duplicate/delete; bind image from image_id or workspace path, fit/pan/zoom/rotate/switch history/clear; edit per-panel NAI genConfig (prompts, characters, model, refs) and recommend_resolution. See references/comic.md.`
- **Actions**：
  - Read：`list` | `read` | `recommend_resolution`
  - Edit：`add_rect` | `add_polygon` | `update` | `transform` | `set_vertex` | `offset_edge` | `split` | `convert_type` | `duplicate` | `reorder` | `set_image` | `fit_image` | `transform_image` | `select_history_image` | `clear_image` | `update_gen_config` | `set_ref_image` | `add_vibe` | `add_precise_ref` | `clear_refs`
  - Danger：`delete_panel` | `remove_vibe` | `remove_precise_ref`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - `page_id` *(optional string)*
  - `panel_id` *(optional string)*
  - `name` *(optional string, maxLength 120)*
  - `panel_type` *(optional enum: `'normal' | 'overlay'`)*
  - `layer_id` *(optional string)*
  - `section` *(optional integer -1..1)*
  - `x` / `y` / `width` / `height` *(optional numbers)*: `add_rect`
  - `points` *(optional array of `{x: number, y: number}`, minItems 3, maxItems 64)*: `add_polygon` / `update` 直接替换顶点
  - `dx` / `dy` *(optional numbers)*: `transform` / `offset_edge` / `duplicate` 位移
  - `rotation_deg` *(optional number)*: `transform` 旋转角度（度）
  - `vertex_index` *(optional integer >= 0)*: `set_vertex` 顶点索引
  - `edge_index` *(optional integer >= 0)*: `offset_edge` 边索引
  - `target_x` / `target_y` *(optional numbers)*: `set_vertex` 目标坐标
  - `cut_path` *(optional array of `{x: number, y: number}`, minItems 2, maxItems 32)*: `split` 切割直线或折线
  - `gutter` *(optional number 0..48)*: `split` 沟槽宽（省略使用当前 `cutGutter`）
  - `border_width` *(optional number 0..20)*
  - `border_color` *(optional string or integer)*
  - `order` *(optional number)* / `delta` *(optional integer)*: `reorder`
  - **图片绑定与构图**：
    - `image_id` *(optional string)* / `path` *(optional string)*: 复用 `studio.loadImage`（支持 `gallery:<ID>`, `selected`, `online:...`, `reference:...`, 工作区相对路径）
    - `fit` *(optional enum: `'cover' | 'contain'`)*: 默认 `cover`
    - `image_offset_x` / `image_offset_y` *(optional numbers)*
    - `image_scale` *(optional number 0.05..20)*
    - `image_rotation_deg` *(optional number -360..360)*
    - `history_path` *(optional string)*: `select_history_image` 切换到 `panel.imageHistoryPaths` 中的某条相对路径
  - **分镜独立生图配置（`update_gen_config`）**：
    - `gen_config` *(optional object)*：
      - `prompt` *(string)*, `negative_prompt` *(string)*, `model` *(string)*, `width` *(int)*, `height` *(int)*, `steps` *(int 1..50)*, `cfg_scale` *(number 0..20)*, `sampler` *(string)*, `noise_schedule` *(string)*, `cfg_rescale` *(number 0..1)*, `seed` *(int -1..4294967295)*, `smea` *(bool)*, `smea_auto` *(bool)*, `smea_dyn` *(bool)*, `variety_plus` *(bool)*, `uc_preset` *(int)*, `quality_toggle` *(bool)*, `strength` *(number 0..1)*, `noise` *(number 0..1)*
      - `quality_preset_mode` *(enum: `'naiDefault' | 'none' | 'custom' | 'naiLight'`)*
      - `uc_preset_mode` *(enum: `'naiDefault' | 'none' | 'custom' | 'naiLight'`)*
      - `img2img_enabled` *(bool)*, `batch_count` *(int 1..8)*
      - `global_ai_choice` *(bool)*
      - `characters` *(array of `{id?, name?, gender?: 'female'|'male'|'other', prompt?, negative_prompt?, enabled?, position_mode?: 'aiChoice'|'custom', x?: 0..1, y?: 0..1}`)*
  - **分镜私有参考图**：
    - `ref_slot` *(optional enum: `'source' | 'mask'`)*: 用于 `set_ref_image`（支持 `clear: true` 清除）
    - `ref_type` *(optional enum: `'character' | 'style' | 'characterAndStyle' | 'outfit'`)*: 用于 `add_precise_ref`
    - `prefer_same_outfit` *(optional boolean)*
    - `strength` *(optional number 0..10)*, `fidelity` *(optional number 0..10)*, `info_extracted` *(optional number 0.01..1)*, `enabled` *(optional boolean)*, `display_name` *(optional string)*, `vibe_encoding` *(optional string)*
    - `ref_index` *(optional integer >= 0)* / `ref_id` *(optional string)*: 用于 `remove_vibe` / `remove_precise_ref`
    - `ref_kind` *(optional enum: `'all' | 'source' | 'mask' | 'vibe' | 'precise'`)*: 用于 `clear_refs`
  - **分辨率推荐**：
    - `prefer_opus_free` *(optional boolean, default true)*
    - `apply` *(optional boolean, default false)*: `recommend_resolution` 若为 `true`，注意只在 `update_gen_config` 或单独参数处理——**重要**：为保证 `recommend_resolution` 始终是严格纯只读（`ExternalToolAccess.read`），`recommend_resolution` 绝不写状态，仅返回 `{ primary, options, panel_aspect_ratio }`；外部 Agent 拿到推荐宽高后通过 `update_gen_config` 写入！

---

### 工具 5：`comic_element`（对话框气泡、独立文字/拟声词与贴纸全操作）

- **Description**（≤600 chars）：
  `Create, edit, style, transform, reorder or delete comic elements: 21 speech bubble presets (fill/stroke/speed-lines/tail tip & roots/custom Bezier contours), horizontal or vertical-rl manga text & SFX (font, weight, slant, scaleX, spacing, outline, glow/shadow, bg, jitter, tate-chu-yoko, 16+ text style presets), and built-in/custom stickers (tint, blendMode, feather, tile, cropMask). See references/comic.md.`
- **Actions**：
  - Read：`list` | `read`
  - Edit：`add_bubble` | `add_text` | `add_sticker` | `update` | `update_bubble_tail` | `update_bubble_contours` | `split_bubble_curve` | `set_bubble_node` | `reset_bubble_contours` | `apply_text_preset` | `duplicate` | `reorder` | `set_layer`
  - Danger：`delete_element`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - `page_id` *(optional string)*, `element_id` *(optional string)*
  - `kind_filter` *(optional enum: `'bubble' | 'text' | 'sticker'`)*: 用于 `list`
  - **通用定位与仿射变形**：
    - `name` *(string)*, `layer_id` *(string)*, `order` *(number)*, `delta` *(integer)*
    - `x` / `y` / `width` / `height` *(numbers)*；`center_x` / `center_y` *(numbers，创建时可替代 x/y 居中放置)*
    - `dx` / `dy` *(numbers，用于 `duplicate` 偏移)*
    - `rotation_deg` *(number)*, `skew_x_deg` *(number -60..60)*, `skew_y_deg` *(number -60..60)*, `flip_x` *(bool)*, `flip_y` *(bool)*
    - `opacity` *(number 0..1)*, `feather_px` *(number 0..64)*
    - `crop_mask` *(array of `{x: 0..1, y: 0..1}`, minItems 3, maxItems 32)*
  - **气泡专属参数（`SpeechBubbleSpec`）**：
    - `bubble_preset` *(enum of all 21 `ComicSpeechBubblePreset.id`: `'speech' | 'speech-right' | 'ellipse' | 'round-box' | 'caption' | 'thought' | 'cloud' | 'shout' | 'impact' | 'whisper' | 'speed' | 'electric' | 'jaggy-small' | 'jaggy-wide' | 'vibration' | 'mumble' | 'announcement' | 'whisper-oval' | 'burst-fine' | 'jagged-star' | 'speed-oval'`)*
    - `fill_color` *(string|int)*, `has_fill` *(bool)*, `stroke_color` *(string|int)*, `stroke_width` *(number 0..32)*, `show_speed_lines` *(bool|null)*
    - `tail_tip` / `tail_root_a` / `tail_root_b` *(`{x: number, y: number}` | null，0..100 空间)*
    - `custom_contours` *(array of array of `{x, y, inX?, inY?, outX?, outY?, smooth?}`)*
    - `contour_index` *(int >= 0)*, `node_index` *(int >= 0)*, `handle` *(enum: `'anchor' | 'in' | 'out'`)*, `separate` *(bool)*: 用于 `split_bubble_curve` / `set_bubble_node`
  - **文字与专业漫画排字参数（气泡与文字共用）**：
    - `text` *(string, maxLength 4000)*
    - `text_preset_id` *(string)*: 创建或 `apply_text_preset` 时一键套用 16 套内置或用户自定义 `ComicTextStylePreset`（套用后若有同时传入的显式字段则以显式字段覆盖！）
    - `font_family` *(string)*, `font_size` *(number 6..400)*, `font_weight` *(integer 100..900)*, `bold` *(bool)*, `italic` *(bool)*
    - `slant_deg` *(number -30..30)*, `letter_spacing` *(number -20..60)*, `line_height` *(number 0.8..3.0)*, `scale_x` *(number 0.5..1.6)*
    - `text_align` *(enum: `'left' | 'right' | 'center' | 'justify' | 'start' | 'end'`)*
    - `writing_mode` *(enum: `'horizontal-tb' | 'vertical-rl'`)*
    - `text_color` *(string|int)*, `text_stroke_color` *(string|int)*, `text_stroke_width` *(number 0..40)*
    - `glow_enabled` *(bool)*, `glow_color` *(string|int)*, `glow_blur_radius` *(number 0..64)*, `glow_offset_x` *(number -64..64)*, `glow_offset_y` *(number -64..64)*
    - `text_bg_color` *(string|int|null)*
    - `jitter_amount` *(number 0..12)*, `tate_chu_yoko` *(bool)*
  - **贴纸专属参数（`add_sticker` / `update`）**：
    - `sticker_id` *(string)*: 内置 157 枚或自定义贴纸 ID（自动查 `comicStickerProvider` 填充 `assetPath`、`isBuiltin`、原始宽高、`defaultBlendMode`、`tileable` 并记录最近使用）
    - `image_id` *(string)* / `path` *(string)*: 将任意 W.O.F 图库/历史/工作区图片拷贝入工程 `assets/stickers/` 作为自包含自定义贴纸或图片气泡
    - `blend_mode` *(enum: `'srcOver' | 'multiply' | 'screen' | 'overlay' | 'darken' | 'lighten' | 'colorDodge' | 'colorBurn' | 'hardLight' | 'softLight' | 'difference' | 'exclusion' | 'plus' | 'modulate' | 'hue' | 'saturation' | 'color' | 'luminosity'`)*
    - `tint_color` *(string|int|null)*: 任意 RGBA 染色，`null` 清除恢复原色
    - `tileable` *(bool)*, `tile_scale` *(number 0.1..8.0)*

---

### 工具 6：`comic_color`（漫画调色盘、批量改色、画笔色与画布吸管取色）

- **Description**（≤600 chars）：
  `Comic Workbench color & palette tools: read 8 manga palette presets and 24 recent colors, record recent colors, set active brush color/width, apply or batch-recolor page background, panel borders, bubble fill/stroke, text/stroke/glow/bg, sticker tint, or stroke colors (#RRGGBB / #RRGGBBAA), and sample exact rendered canvas pixels at (x,y) like the eyedropper. See references/comic.md.`
- **Actions**：
  - Read：`palette` | `sample_pixel`
  - Edit：`apply` | `batch_recolor` | `record_recent` | `set_brush`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - `page_id` *(optional string)*
  - `target_type` *(optional enum: `'page_background' | 'panel_border' | 'bubble_fill' | 'bubble_stroke' | 'text' | 'text_stroke' | 'text_glow' | 'text_bg' | 'sticker_tint' | 'stroke'`)*: 用于 `apply` / `batch_recolor`
  - `target_id` *(optional string)*: 单项改色时的 `panel_id` / `element_id` / `stroke_id`（`page_background` 可省略）
  - `target_ids` *(optional array of strings, maxItems 200)*: `batch_recolor` 指定批量目标 ID；省略时作用于当前页匹配 `target_type` 的全部对象！
  - `color` *(optional string|int|null)*: 目标颜色（`sticker_tint` / `text_bg` 传 `null` 清除）
  - `has_fill` *(optional boolean)*: 针对 `bubble_fill` 可同步开关填充
  - `glow_enabled` *(optional boolean)*: 针对 `text_glow` 可同步开关外发光
  - `stroke_width` *(optional number)*: 可选同步设置边框/描边/笔迹宽度
  - `brush_width` *(optional number 1..64)*: 用于 `set_brush`
  - `record_recent` *(optional boolean, default true)*: 改色时是否记入最近使用色
  - `points` *(optional array of `{x: number, y: number}`, minItems 1, maxItems 64)*: 用于 `sample_pixel` 批量吸管取色（也支持快捷单点 `x`, `y`）
  - `x` / `y` *(optional numbers)*: `sample_pixel` 单点快捷坐标
- **核心返回**：
  - `palette`: `{ manga_palette: [{name, hex, argb}], recent_colors: [{hex, argb}], brush: {color, width} }`
  - `sample_pixel`: `{ page_id, width, height, samples: [{x, y, hex, argb, r, g, b, a}] }`

---

### 工具 7：`comic_assets`（全套资产发现与库管理：模板/字体/文字样式预设/气泡预设/贴纸）

- **Description**（≤600 chars）：
  `Discover and manage all Comic Workbench assets: search 168+ built-in/custom templates, 20 bundled comic font files + WOF/custom/system fonts, 16+ text style presets, 21 speech bubble presets, and 157 built-in (97 with SVG) + custom stickers. Also manage custom templates/categories/overrides, custom fonts, custom text presets, and custom stickers/favorites. See references/comic.md.`
- **Actions**：
  - Read：`templates` | `template_detail` | `template_categories` | `fonts` | `text_presets` | `bubble_presets` | `stickers` | `sticker_packs` | `external_sources`
  - Edit：`save_page_as_template` | `overwrite_template` | `rename_template` | `toggle_template_favorite` | `toggle_template_hidden` | `assign_template_category` | `reorder_template` | `create_template_category` | `rename_template_category` | `export_templates` | `import_templates` | `reset_template_overrides` | `refresh_fonts` | `import_font` | `save_text_preset` | `refresh_stickers` | `import_sticker` | `toggle_sticker_favorite` | `set_show_mature`
  - Danger：`delete_template` | `delete_template_category` | `delete_custom_font` | `delete_text_preset` | `delete_custom_sticker`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - **检索与分页通用参数**：
    - `query` *(optional string, maxLength 200)*: 中/英/日/标签模糊检索
    - `category` *(optional string)*: 模板分类 ID（含 `'all'`, `'favorites'`, 11 内置分类与自定义分类）或贴纸二级分类
    - `pack` *(optional enum: `'01_manga_general' | '02_manga_monochrome' | '03_mature_effects' | 'custom'`)*: 贴纸大分区
    - `font_group` *(optional enum: `'wof_builtin' | 'claude_style' | 'manga_dialogue' | 'doujin_sfx' | 'cn_kr_modern' | 'system' | 'custom'`)*
    - `favorites_only` *(optional boolean)*, `recent_only` *(optional boolean)*, `include_hidden` *(optional boolean)*, `include_mature` *(optional boolean)*, `include_system_fonts` *(optional boolean, default false，避免一次刷出数百系统字体撑爆上下文)*, `tintable_only` *(optional boolean)*, `tileable_only` *(optional boolean)*, `is_spread` *(optional boolean)*, `has_overlay` *(optional boolean)*
    - `offset` *(optional integer >= 0, default 0)*, `limit` *(optional integer 1..200, default 50)*
  - **模板管理参数**：
    - `template_id` *(string)*, `template_ids` *(array of strings, maxItems 200)*, `name` *(string)*, `tags` *(array of strings)*, `category_id` *(string)*, `old_index` *(int)*, `new_index` *(int)*, `path` *(string，工作区相对导入/导出 JSON 或字体/贴纸路径)*, `raw_json` *(string，直接导入模板 JSON)*
  - **字体 / 文字样式预设 / 贴纸管理参数**：
    - `font_id` *(string)*, `preset_id` *(string)*, `preset` *(object，完整 `ComicTextStylePreset` 字段)*, `sticker_id` *(string)*, `image_id` *(string)*, `category_folder` *(string)*, `show_mature` *(boolean)*
- **核心返回亮点**：
  - `templates` 返回分页 `{ total, offset, limit, items: [{id, name_zh, name_en, effective_name, category, effective_category, panel_count, is_spread, has_overlay, custom, favorite, hidden, aspect_ratio, gutter, tags, description_zh}] }`
  - `template_detail` 返回含完整归一化 `panels` 多边形坐标
  - `fonts` 返回 `{ total, group_counts, custom_folder_path, items: [{id, family, display_name_zh, display_name_en, group, recommended_scale_x, supports_vertical, is_google_font, is_custom, sample_text}] }`
  - `stickers` 返回 `{ total, offset, limit, show_mature_effects, custom_folder_path, items: [{id, pack, category, category_zh, name_zh, name_en, name_ja, tags, format, width, height, default_blend_mode, tintable, tileable, is_mature, is_builtin, has_svg, favorite}] }`
  - `bubble_presets` 一次返回全部 21 种预设完整元数据（`id`, `name_zh`, `name_en`, `aspect_ratio`, `text_box`, `has_speed_lines`, `is_dashed`）
  - `text_presets` 返回全部 16 套内置 + 用户自定义预设完整排版参数

---

### 工具 8：`comic_export`（无头/离屏 1:1 渲染预览、高清导出与主画廊另存）

- **Description**（≤600 chars）：
  `Offscreen 1:1 Comic Workbench rendering and export (works even when Studio is not on the Comic page): preview_page renders a page PNG and optionally returns a vision image block; export_page_png saves HD PNG(s) with RTL/LTR spread splitting to .W.O.F/outputs/; export_all_zip exports all pages as PNG ZIP; export_project_zip exports editable .wofcomic.zip; save_panel_to_gallery copies a panel image to WOF Gallery. See references/comic.md.`
- **Actions**：
  - Read：`preview_page`
  - Edit：`export_page_png` | `export_all_zip` | `export_project_zip` | `save_panel_to_gallery`
- **Parameters Schema**：
  - `action` *(required)*: enum above
  - `project_id` *(optional string)*: 省略为当前活跃工程
  - `page_id` *(optional string)*: 省略为当前活跃页
  - `panel_id` *(optional string)*: 用于 `save_panel_to_gallery`
  - `scale` *(optional number 0.25..4.0)*: `preview_page` 默认 `0.5`（轻量快速），`export_page_png` / `export_all_zip` 默认 `1.0`（原分辨率高清）
  - `split_spread` *(optional boolean)*: 是否遵循或覆盖 `page.splitSpreadOnExport`（默认跟随页面设置；`preview_page` 默认 `false` 看完整跨页）
  - `include_image` *(optional boolean)*: `preview_page` 默认 `true`、`export_page_png` 默认 `false`。当为 `true` 且 `studio.allowsImages == true` 时，自动通过 `optimizePromptAssistantImagePartForUpload` 压缩一份视觉副本作为 MCP `image` content block 返回，让多模态外部 Agent 单轮即完成“修改 -> 视觉验收”闭环！
  - `include_custom_templates` *(optional boolean, default true)*: `export_project_zip` 是否打包用户自定义模板
  - `file_name` *(optional string, maxLength 160)*: 自定义导出基文件名（不含目录穿越）
- **核心返回**：
  - `preview_page`：`{ ok: true, page_id, width, height, scale, png_bytes, image_included }`（**不落盘**，纯只读，支持 `readonly` 模式；同时附带 `content[1] = {type:'image', mimeType, data}`）
  - `export_page_png`：`{ ok: true, page_id, scale, split_count, files: [{ path, absolute_path, width, height, bytes }] }`（`path` 位于 `.W.O.F/outputs/`，可直接传给 `image_read(path=...)` 或由外部 Agent 本地读取）
  - `export_all_zip` / `export_project_zip`：`{ ok: true, project_id, page_count, path, absolute_path, bytes }`
  - `save_panel_to_gallery`：`{ ok: true, panel_id, saved_path }`

---

### 工具 9：`comic_batch`（原子多步编排与 `$ref` 链式引用）

- **Description**（≤600 chars）：
  `Execute up to 64 non-destructive Comic Workbench operations sequentially in a single call with a single final save and optional preview_after PNG. Supports step aliases (as) and "$ref:alias.field" substitution so you can apply a template, bind panel images, add bubbles/text/stickers, and color them in one round-trip. Destructive delete/remove actions are rejected; call dedicated tools instead. See references/comic.md.`
- **Actions**：
  - Edit：`execute`
- **Parameters Schema**：
  - `action` *(required)*: `E(['execute'])`
  - `steps` *(required array of objects, minItems 1, maxItems 64)*：
    - `tool` *(required enum: `'comic_project' | 'comic_layer' | 'comic_panel' | 'comic_element' | 'comic_color' | 'comic_assets'`)*
    - `arguments` *(required object)*: 对应工具的完整参数对象（字符串值若匹配 `^\$ref:([A-Za-z0-9_-]+)\.([A-Za-z0-9_.\[\]]+)$`，执行前自动从前置步骤 `as` 结果中解析替换，例如 `"$ref:b1.element.id"` 或 `"$ref:tpl.page.panels[0].id"`）
    - `as` *(optional string, pattern `^[A-Za-z0-9_-]{1,32}$`)*: 步骤别名，供后续步骤 `$ref` 引用
  - `stop_on_error` *(optional boolean, default true)*
  - `preview_after` *(optional boolean, default false)*: 全部完成后自动渲染当前页并返回视觉预览图
  - `preview_scale` *(optional number 0.25..2.0, default 0.5)*
- **安全约束**：
  - 任何子步骤的 `arguments.action` 若命中 `(?:^|_)(?:delete|delete_empty|move|move_file|remove)(?:$|_)`，在执行第 0 步前整批预检拒绝并抛 `invalid_comic_args`（保障权限模型与 `external_access.dart` 一致，不绕过 `danger` 审批）。
  - 执行期间不逐 step 刷盘，全部步骤完成后统一 `await wsNotifier.saveNow()` 一次原子落盘。

---

## 5. 版本规划、打包同步与验证门禁

### 5.1 版本升级规划

- **上一版本**：`pubspec.yaml` 为 `2.8.0+171`，Git Tag 为 `v2.8.0-comic.1`。
- **本版升级**：
  - `pubspec.yaml`: `version: 2.8.0+172`
  - Release DisplayVersion / Git Tag: `2.8.0-comic.2` / `v2.8.0-comic.2`
  - `CHANGELOG.md`: 新增 `v2.8.0-comic.2` 章节，记录漫画工作台 2.0 外部 Agent 全能力桥接（9 个 `comic_*` MCP/CLI/内置工具、离屏高清渲染与视觉闭环、168 模板/20 字体/157 贴纸/21 气泡/调色吸管全量开放）。
- **注意**：版本号与 `CHANGELOG.md` 变更留待发布收尾阶段由 Coordinator 统一落盘，并行执行代理（`@flutter-bridge` / `@mcp-bridge`）不改 `pubspec.yaml`。

### 5.2 `tool/nai_agent` -> `tools/nai-agent` 打包同步关键机制

经核查 `scripts/windows_release_payload.py`（L82–104）与 `scripts/package_windows_release.ps1`（L92）：
1. 打包脚本通过 **`git ls-files -z -- tool/nai_agent`** 收集需要同步到发行目录 `tools/nai-agent/` 的文件（自动跳过 `test/` 和 `node_modules/`，再单独整目录拷贝 `node_modules/` 与 `node.exe` v24.18.0）。
2. **关键打包红线**：任何在 `tool/nai_agent/` 下**新建**的文件（尤其是 `tool/nai_agent/lib/comic-tools.mjs` 与 `tool/nai_agent/skills/nai-studio/references/comic.md`）在运行 `scripts/package_windows_release.ps1` 前**必须先 `git add`**（纳入 Git 追踪），否则发行包 `tools/nai-agent/` 会静默遗漏新文件导致运行时 `ERR_MODULE_NOT_FOUND`！
3. 已安装的运行目录 `<WOF_STUDIO_DIR>` 仅作只读参考（其中 `tools/nai-agent/node.exe` 为 v24.18.0，打包时可通过 `-NodeRuntimeDirectory "<WOF_STUDIO_DIR>\tools\nai-agent"` 复用）。

### 5.3 联合验收命令清单

实现完成后须全部通过：
1. **Node 侧离线 + 契约单测**（在 `tool/nai_agent` 目录运行）：
   - `node --test test/comic-tools.test.mjs test/domain-tools.test.mjs test/skills.test.mjs test/external-mcp.test.mjs test/schema-validation.test.mjs`
   - `node external-mcp.mjs --list`（验证输出恰好 36 个工具，含全部 9 个 `comic_*`）
   - `node external-mcp.mjs --schema comic_panel` / `comic_element` / `comic_assets` / `comic_export`（验证离线 Schema 输出无误）
2. **Flutter 侧单测与跨语言权限测试**（在仓库根目录运行）：
   - `flutter test test/core/nai_agent/external_access_test.dart`（验证 Dart 与 Node 34 个业务工具权限 100% 一致）
   - `flutter test test/presentation/providers/nai_agent/comic_bridge_test.dart`
   - `flutter test test/presentation/providers/nai_agent/external_bridge_test.dart`
   - `dart analyze lib/core/nai_agent lib/presentation/providers/nai_agent lib/presentation/providers/comic lib/data/services/comic`

---

## 6. 严格文件所有权边界表（零冲突并行施工）

| 执行代理 | 独占新增文件 | 独占修改文件 | 禁止触碰 |
|---|---|---|---|
| **`@flutter-bridge`** | • `lib/presentation/providers/nai_agent/nai_agent_comic_binding.dart`<br>• `lib/presentation/providers/nai_agent/nai_agent_comic_panel_actions.dart`<br>• `lib/presentation/providers/nai_agent/nai_agent_comic_element_actions.dart`<br>• `lib/presentation/providers/nai_agent/nai_agent_comic_asset_actions.dart`<br>• `test/presentation/providers/nai_agent/comic_bridge_test.dart` | • `lib/core/nai_agent/tool_catalog.dart`<br>• `lib/core/nai_agent/external_access.dart`<br>• `lib/presentation/providers/nai_agent/nai_agent_studio_provider.dart`<br>• `lib/presentation/providers/comic/comic_workspace_provider.dart`<br>• `lib/presentation/providers/comic/comic_font_provider.dart`<br>• `lib/presentation/providers/comic/comic_sticker_provider.dart`<br>• `lib/data/services/comic/comic_export_service.dart`<br>• `test/presentation/providers/nai_agent/external_bridge_test.dart`（更新 `hasLength(27)` -> `36`） | 禁止修改 `tool/nai_agent/**`、`pubspec.yaml`、`CHANGELOG.md`、`docs/**` |
| **`@mcp-bridge`** | • `tool/nai_agent/lib/comic-tools.mjs`<br>• `tool/nai_agent/skills/nai-studio/references/comic.md`<br>• `tool/nai_agent/test/comic-tools.test.mjs` | • `tool/nai_agent/lib/domain-tools.mjs`<br>• `tool/nai_agent/lib/extensions/permissions.mjs`<br>• `tool/nai_agent/external-mcp.mjs`（仅更新 `usage` 帮助文案）<br>• `tool/nai_agent/skills/nai-studio/SKILL.md`<br>• `tool/nai_agent/test/external-mcp.test.mjs`（更新 `25 -> 34`、`27 -> 36` 及 `comic_*` 断言）<br>• `README.md`（按 #204 精简去 AI 味规范更新附属版声明与极简漫画桥接说明） | 禁止修改 `lib/**`、`test/**`、`pubspec.yaml`、`CHANGELOG.md`、`docs/**` |
| **`@coordinator`（收尾/打包）** | — | • `pubspec.yaml`（`2.8.0+172`）<br>• `CHANGELOG.md`（`v2.8.0-comic.2`）<br>• `git add` 新增 `tool/nai_agent/` 文件后执行打包与全套测试 | — |
