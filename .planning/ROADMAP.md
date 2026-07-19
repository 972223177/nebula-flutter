# 路线图

## v1.0 已完成阶段

### 阶段 1：基础设施
**目标**：搭建项目的基础通信骨架和核心服务层。
**状态**：✅ 完成

### 阶段 2：核心功能
**目标**：实现即时通讯的核心业务功能（会话列表、私聊、消息状态、好友管理、推送分发、Drift SSOT）。
**状态**：✅ 完成

### 阶段 3：群聊 & 高级功能
**目标**：扩展群聊能力和用户搜索。
**状态**：✅ 完成

### 阶段 4：体验优化 & 安全加固
**目标**：提升用户体验（骨架屏、下拉刷新、网络指示器、错误处理）+ 安全修复。
**状态**：⬜ 部分完成

### 阶段 5：测试 & 发布
**目标**：全面质量保障和发布准备（测试 + CI/CD）。
**状态**：⬜ 未开始

### 阶段 6：收尾
**目标**：里程碑收尾与归档。
**状态**：⬜ 未开始

---

## v1.1 — AI 智能回复集成

**Milestone:** v1.1
**Goal:** 在 IM 中集成完全本地运行的端侧 AI 智能回复功能，独立 LLM Isolate 架构，支持上下文回复 + 输入润色双模式。

### 阶段概览

- [x] **Phase 7: Foundation — 平台检测 + LLM Isolate 基础设施** — 引入 llamadart 依赖，搭建 PlatformCapabilityDetector 和 LLM Isolate 生命周期管理，平台不支持处理
  - ✅ 07-01 INFRA-01：依赖与部署目标升级已完成（llamadart 0.8.12 + dio 5.10.0 + iOS 16.4 / macOS 14.0，`flutter pub get`/`flutter analyze` 绿）
  - ✅ 07-02 INFRA-02：PlatformCapabilityDetector 插件已完成（抽象接口+MethodChannel iOS/Android+桌面 Dart+缓存+诚实裁决 `evaluateCapability`+三 Provider 签名冻结，`flutter analyze` 绿，单测 4/4 通过）
  - ✅ 07-03 INFRA-03：LlmEngineChannel 封装已完成（`LlamaEngine(LlamaBackend()).create()` 无状态 API 封装；streamChat 30s 超时保护 + content 投影；llmEngineChannelProvider 显式 keepAlive + onDispose；canLoadModel RAM 门控落点 llm_memory_gate.dart；M2 真实 API 对齐，`flutter analyze` 绿，单测 5/5 通过）
  - ✅ 07-04 INFRA-05：ModelSetupPage 诚实降级说明页已完成（`/model-setup` 路由注册；ModelSetupNotifier 构造即检测 + Unavailable 状态 + 重试；三态渲染严格遵循 07-UI-SPEC 文案/令牌；Widget 测试 3/3 通过，`flutter analyze` 绿）
- [x] **Phase 8: Model Management — 模型下载 + 加载 + 生命周期** — 双模型 ModelScope 下载、ModelManager、ModelSetupPage、全局 AI 开关（8/8 plans 完成）
- [x] **Phase 9: AI Services — 上下文选择 + Prompt 构建 + 输出过滤** — DynamicContextSelector、SmartReplyService、OutputFilter、OOM 防护全链路、Tool Calling 框架、多模态地基（8/8 plans 完成，35 用例全绿）
- [x] **Phase 10: Smart Reply UI — SmartReplyBar + Provider + ChatPage 集成** — SmartReplyBar 六状态 UI、取消链六场景、SettingsPage 集成、KV Cache 复用
- [x] **Phase 11: Quality & Compliance — 测试 + 审查 + AIGC 合规** — 单元/Widget/Golden 测试、代码审查、AIGC [AI] 标注（4/4 plans 完成）

---

## v1.2 — Aurora UI 重构（极光暗色视觉契约统一）

**Milestone:** v1.2
**Goal:** 建立全局一致的极光暗色视觉契约（颜色 / 形状 / 间距 / 动效 / 状态同源），消除 v1 组件间色差与私有实现散落，业务层 100+ 文件迁移到统一组件库。

### 阶段概览

- [x] **Phase 12: THEME 令牌层 + 视觉回归门禁** — AuroraColors ThemeExtension + 全量设计令牌（AppShape/AppText/AppOpacity/AppIconSize/NebulaIcon）+ IconTheme 家族补全 + navigationBarTheme + 5 项补充 ComponentTheme + golden_toolkit 基线 + A11Y 对比度/缩放契约（12-06 补完接线：新令牌在 core/widgets + 11 业务文件消费，消除死令牌）— ✅ 已提交 da676dc
- [x] **Phase 13: CORE 核心导航组件** — NebulaAppBar / NebulaNavigationBar / NebulaScaffold predictive-back / NebulaAvatar(+在线点) / NebulaLogo / NebulaSegmented + 业务页迁移 — ✅ 已提交 3d9634d（7/7 plans；13-03.3 真机验证通过；13 审查 4 WARNING 闭环）
- [ ] **Phase 14: GROUP 分组容器** — NebulaGroup + groupColor 弃用 + 14+ 调用方迁移
- [x] **Phase 15: CTA 与回弹** — NebulaPrimaryCta / NebulaIconCta + chat/ai 输入栏迁移 + reduced-motion 降级
- [ ] **Phase 16: DIALOG 弹窗与抽屉** — NebulaDialog.list/input.multiline + NebulaSheet.search/draggableHalfPanel/menu + barrierColor 统一
- [x] **Phase 17: PROGRESS 进度与横幅** — NebulaRefreshable 合并 + NebulaChatBanner 3 态 + overlay 收敛
- [x] **Phase 18: INJECT 主题注入与图标迁移** — AppTheme 注入 AuroraColors + core/业务 widget 迁移 NebulaIcon + P0 错色修复 + app_colors 禁令
- [ ] **Phase 19: ROUTE 路由级注入与过渡** — AppInputVariant.authDark 路由级注入 + AppRouteTransitions.sharedAxis + iOS/macOS Cupertino 过渡
- [ ] **Phase 20: WRAPUP 收尾与文档** — main.dart 抽离 + 文档更新 + after-v2 golden gate + main_test 集成

## Phase Details (v1.2)

### Phase 12: THEME 令牌层 + 视觉回归门禁

**Goal**: 建立视觉契约的令牌基座——AuroraColors ThemeExtension（dark/light）+ 全量设计令牌类 + IconTheme 家族补全 + navigationBarTheme + 5 项补充 ComponentTheme；引入 golden_toolkit 在 Phase 0 归档 before-v2 基线；确立 A11Y 对比度与 text scaling 验收基线。

**Depends on**: v1.1（AppTheme._build 已存在，M3 surfaceContainer 体系可用）

**Requirements**: THEME-01..10, VISREG-01, A11Y-03, A11Y-04（A11Y-01 贯穿后续 phase）

**Success Criteria** (what must be TRUE):
1. `AuroraColors` ThemeExtension 实现 `copyWith`/`lerp`，含 `dark`/`light` 常量（seedDeep/aurora/auroraGradient/onDeep/barrier 等品牌私有色），注入 `AppTheme._build` 后 `Theme.of(context).extension<AuroraColors>()` 可取
2. `AppShape`/`AppText`/`AppOpacity`/`AppIconSize`/`NebulaIcon` 完成，消除 `app_theme` 散落 28dp 圆角、`TextStyle.copyWith` 散落、`withValues(alpha:0.3-0.5)` 硬编码与 `Icon(color:,size:)` 散落
3. `app_theme.dart` 补全 IconTheme 家族（appBar/iconButton/chip/listTile/bottomNav）+ `navigationBarTheme`（M3 NavigationBar 选中 indicator + 选中/未选中 icon/label 色）+ `tabBarTheme`/`tooltipTheme`/`popupMenuTheme`/`textSelectionTheme`/`splashFactory` 共 5 项补充 ComponentTheme，grep 上述字段均存在
4. `golden_toolkit` 引入，`docs/_ui_baseline/before-v2/` 归档 7+ 关键页（首页/会话/好友/设置/启动/登录/ai_assistant/chat）golden 基线，CI 可跑 `flutter test --update-goldens` 生成 `after-v2/`
5. `A11Y-03` 对比度清单：aurora-on-dark token（onDeep/onDeepMuted/aurora/tertiary）在 `seedDeep` 背景上 title/body ≥ 4.5:1、次要文字 ≥ 3:1，实测达标（不扩 AuroraColors 语义 token）
6. `A11Y-04` textScaler 1.5/2.0 下关键列表/设置页不截断（回归 baseline，AppText 不强制固定 fontSize）

**Plans**: 5 plans (12-01 AuroraColors+AppShape / 12-02 AppText+AppOpacity+AppIconSize / 12-03 NebulaIcon+IconTheme家族 / 12-04 navigationBarTheme+5 ComponentTheme / 12-05 golden_toolkit+before-v2基线+A11Y对比度/缩放)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 12-01 | THEME-01, THEME-02 | 1 | AuroraColors ThemeExtension(dark/light, copyWith/lerp) + AppShape 圆角工厂（抽 app_theme 28dp） |
| 12-02 | THEME-03, THEME-04, THEME-05 | 1 | AppText 语义工厂 + AppOpacity alpha 档 + AppIconSize 8 档 |
| 12-03 | THEME-06, THEME-07 | 2 | NebulaIcon 工厂 + NebulaIconSet + IconTheme 家族（appBar/iconButton/chip/listTile/bottomNav） |
| 12-04 | THEME-09, THEME-10 | 2 | navigationBarTheme + tabBar/tooltip/popupMenu/textSelection/splashFactory |
| 12-05 | VISREG-01, A11Y-03, A11Y-04 | 3 | golden_toolkit 依赖 + before-v2 基线归档 + 对比度清单 + textScaler 回归（before-v2 基线经 Phase 12 Follow-up 升级为真实组件级 golden，见下方 Follow-up） |

### Phase 12 Follow-up: 真实化 golden 基线（✅ done）

**背景**：12-05 的 before-v2 基线按 VISREG-01 fallback 约定渲染「代表性占位子树」，与真实页脱节（6/8 偏差严重，详见原 `12-05-SUMMARY.md` deviations 段）。

**目标**：把基线从占位子树升级为真实专属组件，使视觉回归锁住真实组件（`ChatInputBar` / `AiInputBar` / `NebulaListTile` / `AppInputVariant.authDark` 等）。

**方案（已执行 B · 组件级 golden）**：仅对自包含、仅需 Theme + MediaQuery、无需 provider/DB/网络的真实高风险组件单独做 golden，覆盖真实令牌（seedDeep 底 / `AppElevation.glow` 柔光晕 / `auroraGradient` 激活渐变 / `authDark` 下划线变体 / `surfaceContainer*` 填充）——不被整页 provider 拖垮、维护成本低。

**执行结果**：`test/visual_regression/theme_golden_test.dart` 重写为组件级 golden（8 张）：`chat_input_bar_dark` / `chat_input_bar_light` / `chat_input_bar_active_dark` / `ai_input_bar_dark` / `ai_input_bar_light` / `nebula_list_tile_dark` / `nebula_list_tile_light` / `auth_input_dark`。旧 8 张占位页基线（`home/conversation/contacts/settings/splash/login/ai_assistant/chat_dark.png`）已 `git rm`；新基线 `--update-goldens` 重生成并入库（`.gitignore` 已加 `test/**/*.png` 忽略散落产物，并对基线目录加否定例外强制跟踪）；`flutter test test/visual_regression/` 8 passed、0 意外 diff。

**暂未纳入（非自包含 / 私有，留待对应 Phase 抽提后补）**：
- `_AuroraTabPill`（home_page 私有 → Phase 13-02 `NebulaNavigationBar` 抽出后补）
- `OomBanner`（ConsumerWidget，需 `oomMonitorProvider` override → Phase 10 / WRAPUP）

**状态**：✅ done（已同步更新 `12-05-PLAN.md` / `12-05-SUMMARY.md` 与 `docs/_ui_baseline/README.md` 的 VISREG-01 描述与 deviations 段）。

### Phase 13: CORE 核心导航组件

**Goal**: 抽离导航与品牌级组件（NebulaAppBar/NebulaNavigationBar/NebulaScaffold predictive-back/NebulaAvatar/NebulaLogo/NebulaSegmented），迁移业务页，修复 Android predictive back 抽屉返回。

**Depends on**: Phase 12（令牌 + navigationBarTheme 就绪）

**Requirements**: CORE-01..08, A11Y-01, A11Y-02(partial)

**Success Criteria**:
1. `NebulaAppBar`（hairline 渐入 + 暗色透明背景 + scrollOffset 注入）替换散落 stock AppBar；`NebulaNavigationBar`（aurora 选中 pill）替换 `home_page._AuroraTabPill`
2. `NebulaScaffold.onDrawerChanged` 联动 `SystemNavigator.setFrameworkHandlesBack`（打开抽屉 true / 关闭按 `Navigator.canPop()`），**需真机/模拟器验证**预测返回（单测为 false confidence，见 dev-environment.md）
3. `NebulaAvatar`（头像 + primary glow 唯一来源 + 可选 `presence`/`onlineDotColor` 在线点 token）迁移 7+ 文件；`NebulaLogo` 迁移 `login_page` 私有块
4. `NebulaSegmented<T>` 抽离 `smart_reply_bar._ModeSegmented`/`._ModeTab` 直角分段控件，配置 `segmentedButtonTheme`
5. 业务页迁移到 `NebulaAppBar`（ai_assistant_page / character_create_page / chat_page ×4 / register_page / login_page）
6. `A11Y-01`：上述组件 light + dark widget test 各跑一次，断言不抛出、色值取自对应 brightness

**Plans**: 7 plans (13-01 NebulaAppBar / 13-02 NebulaNavigationBar / 13-03 NebulaScaffold predictive-back / 13-04 NebulaAvatar+presence / 13-05 NebulaLogo / 13-06 NebulaSegmented / 13-07 业务页迁移)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 13-01 | CORE-01 | 1 | NebulaAppBar（hairline 渐入 + 暗色透明 + scrollOffset） |
| 13-02 | CORE-02 | 1 | NebulaNavigationBar（aurora 选中 pill） |
| 13-03 | CORE-03 | 1 | NebulaScaffold.onDrawerChanged → setFrameworkHandlesBack（真机验证） |
| 13-04 | CORE-04, CORE-08 | 2 | NebulaAvatar + presence 在线点 token（AppBadge 保持私有） |
| 13-05 | CORE-05 | 2 | NebulaLogo 迁移 login_page |
| 13-06 | CORE-07 | 2 | NebulaSegmented<T> + segmentedButtonTheme |
| 13-07 | CORE-06 | 3 | 业务页迁移到 NebulaAppBar（含 light/dark 测试） |

### Phase 14: GROUP 分组容器

**Goal**: 落实 P1 Surface 同源——NebulaGroup 分组容器接管圆角归属，NebulaListTile.groupColor 弃用并迁移 14+ 调用方。

**Depends on**: Phase 12（AppShape/AppSpacing 令牌）

**Requirements**: GROUP-01..03, A11Y-01

**Success Criteria**:
1. `NebulaGroup` 容器（`color` 满 alpha 或 null 透明 + `gap` + 自动圆角归属）落实 P1 同源，Scaffold 与 tile 同色
2. `NebulaListTile.groupColor` 标 `@Deprecated`；grep `groupColor: surfaceContainerLow` 返回 0
3. 14+ 调用方一次性迁移（conversation_list_page / group_list_page / friend_request_page / add_friend_page / user_search_delegate / group_info_content / contact_select_list / settings_page / log_viewer_page / create_group_page / ai_assistant 3 处）
4. `A11Y-01`：迁移后组件 light + dark 渲染正确

**Plans**: 3 plans (14-01 NebulaGroup / 14-02 groupColor@Deprecated / 14-03 调用方迁移)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 14-01 | GROUP-01 | 1 | NebulaGroup 容器（gap + 圆角归属 + 满 alpha） |
| 14-02 | GROUP-02 | 1 | NebulaListTile.groupColor @Deprecated |
| 14-03 | GROUP-03 | 2 | 14+ 调用方迁移（分批，每批 widget 测试 + light/dark） |

### Phase 15: CTA 与回弹

**Goal**: 抽离 CTA 组件（NebulaPrimaryCta/NebulaIconCta），统一弹簧回弹，迁移 chat/ai 输入栏发送按钮，落实 reduced-motion 降级。

**Depends on**: Phase 12（AppOpacity/AppShape）+ Phase 13（NebulaAppBar 滚动渐入参考）

**Requirements**: CTA-01..03, A11Y-02

**Success Criteria**:
1. `NebulaPrimaryCta`（36×36 极光渐变 + 按下 0.95 spring）替换 `home_page._HomeCreateCta`
2. `NebulaIconCta`（shape: circle|roundedRect + 命名 size + 弹簧回弹）替换 `chat_input_bar`/`ai_input_bar` 发送按钮，两栏同步迁移避免二次返工
3. `A11Y-02`：CTA 入场/回弹在 `MediaQuery.disableAnimations == true` 时降级为瞬时完成，内容可见

**Plans**: 3 plans (15-01 NebulaPrimaryCta / 15-02 NebulaIconCta / 15-03 双 bar 迁移)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 15-01 | CTA-01 | 1 | ✅ NebulaPrimaryCta + NebulaSpringEffect + AppMotion.defaultSpring |
| 15-02 | CTA-02 | 1 | ✅ NebulaIconCta（shape + 命名 size + spring + sending/disabled states） |
| 15-03 | CTA-03 | 2 | ✅ home_page/_HomeCreateCta + chat_input_bar + ai_input_bar 迁移 + 测试 |

### Phase 16: DIALOG 弹窗与抽屉

**Goal**: 收敛弹窗/抽屉为统一 helper（NebulaDialog.list/input.multiline + NebulaSheet.search/draggableHalfPanel/menu），统一 barrierColor。

**Depends on**: Phase 12（AuroraColors.barrier + tooltip/popupMenu Theme）+ Phase 13（NebulaAppBar 参考）

**Requirements**: DIALOG-01..05, A11Y-01

**Success Criteria**:
1. `NebulaDialog` 抽 `_DialogActions` helper 去重 + 新增 `NebulaDialog.list` + `input` 加 `multiline`
2. `NebulaSheet` 抽 `_NebulaSheetScaffold` + 新增 `NebulaSheet.search`
3. `NebulaSheet.draggableHalfPanel` 迁移 `smart_reply_panel._SmartReplySheet` / `character_picker`
4. 业务弹窗迁移（`character_picker._showRoleActions` → `NebulaSheet.menu`；`first_auth_dialog` / `download_confirm_dialogs` → `NebulaDialog`）
5. `DIALOG-05`：所有 `showModalBottomSheet` 调用方显式传 `barrierColor: AuroraColors.barrier`（BottomSheetThemeData 无此字段），grep 调用方均传或 NebulaSheet 内部统一包
6. `A11Y-01`：弹窗 light + dark 渲染正确

**Plans**: 3 plans (16-01 新工厂+barrierColor / 16-02 smart_reply_panel 迁移 / 16-03 其余迁移目标)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 16-01 | DIALOG-01, DIALOG-02, DIALOG-05, A11Y-01 | 1 | _DialogActions + list/input.multiline/search/draggableHalfPanel 新工厂 + barrierColor 注入 |
| 16-02 | DIALOG-03, A11Y-01 | 1 | smart_reply_panel._SmartReplySheet → NebulaSheet.draggableHalfPanel 迁移 |
| 16-03 | DIALOG-04, DIALOG-05, A11Y-01 | 2 | character_picker/ai_assistant_page/FirstAuthDialog/download_confirm 迁移 |

### Phase 17: PROGRESS 进度与横幅

**Goal**: 合并刷新组件为 NebulaRefreshable，抽 NebulaChatBanner 3 态，收敛 overlay。

**Depends on**: Phase 12（progressIndicatorTheme 已配）+ Phase 13（NebulaScaffold）

**Requirements**: PROGRESS-01..03, A11Y-02

**Success Criteria**:
1. `NebulaRefreshable` 合并 `AppRefreshIndicator`+`NebulaListView`+`RefreshableListView`，旧组件 `@Deprecated`
2. `NebulaChatBanner`（syncError / historyLoading / historyError）迁移 `chat_page` 3 个私有 banner
3. `PROGRESS-03`：收敛 `model_loading_overlay`（复用 LoadingBarrier）、`smart_reply_panel._SpinningRefreshIcon`（改用 RefreshButton）
4. `A11Y-02`：横幅入场动画尊重 reduced-motion

**Plans**: 3 plans (17-01 NebulaRefreshable / 17-02 NebulaChatBanner / 17-03 overlay 收敛)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 17-01 | PROGRESS-01 | 1 | NebulaRefreshable 合并 + 旧组件 Deprecated |
| 17-02 | PROGRESS-02 | 1 | NebulaChatBanner 3 态 + chat_page 迁移 |
| 17-03 | PROGRESS-03 | 2 | model_loading_overlay + SpinningRefreshIcon 收敛 |

### Phase 18: INJECT 主题注入与图标迁移 ✅

**Goal**: AuroraColors 全量吸收 AppColors（6 缺失字段），13 处调用方从 AppColors.* 迁移至 AuroraColors ThemeExtension，落实 app_colors 禁令。

**Depends on**: Phase 12（AuroraColors ThemeExtension）+ 全部组件抽取（13-17）

**Requirements**: INJECT-01, INJECT-02, INJECT-05, A11Y-01

**Success Criteria**:
1. ✅ `AppTheme._build` 注入 `AuroraColors` ThemeExtension（dark/light）— Phase 12 已完成
2. ✅ AuroraColors 扩充 6 缺失字段（seed/onAurora/success/warning/info/danger），copyWith/lerp/fromPalette 均支持
3. ✅ core widget（`app_glow`/`nebula_background`/`empty_state`/`nebula_divider` 等）改走 `Theme.of(context).extension<AuroraColors>()`
4. ✅ 5 个 feature 文件（ai_assistant/group/chat/contact/settings）AppColors → AuroraColors 迁移
5. ✅ `INJECT-03`：Icon 迁移已在早期 Phase（12-17）完成（per D-18-03）
6. ✅ `INJECT-04`：P0 错色已在 Phase 16 完成（per D-18-04）
7. ✅ `INJECT-05`：业务 widget 禁止 import `app_colors.dart`（仅 token 文件保留）
8. ✅ `A11Y-01`：迁移后组件 light + dark 渲染正确（颜色值不变，仅消费路径变更）

**Plans**: 2 plans (18-01 AuroraColors 扩充 / 18-02 调用方迁移) — **全部完成**

| Plan | Requirement | Wave | Status | Description |
|------|-------------|------|--------|-------------|
| 18-01 | INJECT-02 | 1 | ✅ Done | AuroraColors 扩充 6 字段（seed/onAurora/success/warning/info/danger）+ 5 新测试，11/11 全绿 |
| 18-02 | INJECT-02, INJECT-05 | 2 | ✅ Done | 5 features + 4 core widgets 迁移至 auroraColors 扩展，3 comment-only 确认无 import，dart analyze 0 error |

### Phase 19: ROUTE 路由级注入与过渡 ✅

**Goal**: 路由级注入 AppInputVariant.authDark，工厂化 AppRouteTransitions.sharedAxis，iOS/macOS 改 Cupertino 过渡修触控板侧滑。

**Depends on**: Phase 12（AppInputVariant 已存在）+ Phase 18（AuroraColors 注入）

**Requirements**: ROUTE-01..03

**Success Criteria**:
1. ✅ `ROUTE-01`：`AppInputVariant.authDark` 路由级注入（上提 login/register，消除页内双重 Theme）
2. ✅ `ROUTE-02`：抽 `AppRouteTransitions.sharedAxis()` + `_PredictiveSlidePageTransitionsBuilder` 抽到独立文件（Android 可逆位移兼容预测返回）
3. ✅ `ROUTE-03`：chat 路由 `CustomTransitionPage` 内联改工厂；iOS/macOS 改 `CupertinoPageTransitionsBuilder` 修 macOS 触控板侧滑

**Plans**: 3 plans (19-01 authDark路由注入 / 19-02 sharedAxis工厂 / 19-03 Cupertino过渡) — **全部完成**

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 19-01 | ROUTE-01 | 1 | ✅ AppInputVariant.authDark 路由级注入（app_router + login/register） |
| 19-02 | ROUTE-02 | 2 | ✅ AppRouteTransitions + PredictiveSlide 抽离（route_transitions + app_theme + app_router chat） |
| 19-03 | ROUTE-03 | 3 | ✅ iOS/macOS Cupertino 过渡（app_theme pageTransitionsTheme） |

### Phase 20: WRAPUP 收尾与文档

**Goal**: 抽离 main.dart 私有页为共享组件，更新文档，跑通 after-v2 golden gate 与集成测试。

**Depends on**: Phase 12-19 全部

**Requirements**: WRAPUP-01..04, VISREG-01(after-v2), A11Y-01/02 终验

**Success Criteria**:
1. `AppRootShell`/`AppSplashPage`/`AppErrorPage`/`AuroraOrbitGlyph` 抽离，`main.dart` 仅留业务逻辑，行数减少 ≥ 200
2. 更新 `docs/material3-design.md`/`docs/recent-decisions.md`/`CODEBUDDY.md`（组件禁用清单、AuroraColors/AppColors 约定、新组件说明）
3. `WRAPUP-03`：`docs/_ui_baseline/after-v2/` 归档 + 对应 golden 测试，`VISREG-01` 像素 diff 0 意外差异
4. `WRAPUP-04`：`main_test` 集成测试 + 启动页/错误页/root shell widget 测试
5. 全量 `flutter analyze` 0 error/0 warning；`flutter test` 1027 现有 + 新增 ≥ 90 全过；`A11Y-01/02` 终验

**Plans**: 4 plans (20-01 main抽离 / 20-02 文档 / 20-03 after-v2 golden / 20-04 集成测试)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 20-01 | WRAPUP-01 | 1 | main.dart 抽离：AuroraOrbitGlyph→aurora_orbit_glyph.dart, NebulaApp+状态→app_shell.dart, main.dart~95行, 更新集成测试import |
| 20-02 | WRAPUP-02 | 1 | 文档全量更新：CODEBUDDY.md子文档索引, ui-skeleton.md§5.14-§5.22, material3-design.md设计约束, recent-decisions.md§8-§14 |
| 20-03 | WRAPUP-03, VISREG-01 | 2 | after-v2 golden 基线：aurora_after_v2_golden_test.dart（16 golden用例）, `--update-goldens`生成PNG |
| 20-04 | WRAPUP-04 | 2 | 集成测试：app_shell_test.dart（三态启动测试）+ aurora_orbit_glyph_test.dart（渲染测试） |

---

## v1.1 Phase Details（已完成 · 已归档）

### Phase 7: Foundation — 平台检测 + LLM Isolate 基础设施

**Goal**: 建立 AI 推理的基础设施层 — 平台能力可检测、LLM Isolate 可管理、不支持平台有明确提示。用户尚不可见 AI 功能，但开发者可验证 Isolate 生命周期和平台检测逻辑。

**Depends on**: v1.0 基础设施（gRPC Isolate 模式可复用）

**Requirements**: INFRA-01, INFRA-02, INFRA-03, INFRA-05

**Success Criteria** (what must be TRUE):
1. `flutter pub get` 成功拉取 llamadart ^0.8.12 + llamadart_llama_cpp_flutter ^0.0.8 + dio ^5.10.0，iOS 部署目标升级至 16.4+（project.pbxproj 三处 IPHONEOS_DEPLOYMENT_TARGET）+ macOS 14.0+（MACOSX_DEPLOYMENT_TARGET），Podfile 添加 `platform :ios, '16.4'`，项目编译通过（`flutter analyze` 零错误）
2. PlatformCapabilityDetector（位于 `lib/core/services/platform_capability/`）通过 MethodChannel 统一抽象接口查询设备可用内存（bytes）和 GPU 后端（Metal/Vulkan/CPU），结果缓存（设备级不变），业务层通过抽象接口访问不感知平台差异
3. LLM Isolate 可通过 llamadart `LlamaEngine.create()` 无状态 API 成功创建推理实例，`GenerationParams` 封装推理参数（模型路径、上下文、maxTokens、temperature 等），支持 `Future.timeout` 超时检测 + 异常自动重试
4. 不满足 AI 运行条件的平台（无 Metal/Vulkan 且内存不足的 Android、无法运行 dart:isolate 的 Web）展示专用 UI 说明页，告知具体原因（如"您的设备暂不支持此功能：需要 Metal GPU 或 Android Vulkan 1.1+，且至少 4GB 内存"）；无可用模型文件时同样展示 Unavailable 状态页

**Plans**: 4 plans (07-01 INFRA-01 deps+deploy-target / 07-02 INFRA-02 PlatformCapabilityDetector / 07-03 INFRA-03 LlmEngineChannel / 07-04 INFRA-05 degradation pages)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 07-01 | INFRA-01 | 1 | llamadart+dio 依赖 + iOS 16.4/macOS 14.0 部署目标升级 + pub get/analyze 验收 |
| 07-02 | INFRA-02 | 2 | PlatformCapabilityDetector 插件（抽象接口+MethodChannel iOS/Android+桌面 Dart+缓存+裁决）+ Provider 冻结 |
| 07-03 | INFRA-03 | 3 | LlmEngineChannel 封装（R1验证+load/streamChat/generateOnce/dispose+timeout+retry+RAM门控） |
| 07-04 | INFRA-05 | 4 | ModelSetupPage 三态降级页（Unsupported/Unavailable）+ 路由 + ModelSetupNotifier + Widget 测试 |

---

### Phase 8: Model Management — 模型下载 + 加载 + 生命周期

**Goal**: 用户可将 AI 模型从 ModelScope 下载到设备、加载到 GPU/内存、管理模型生命周期。ModelSetupPage 提供完整的下载 UX（进度条、暂停/继续/取消、断点续传），ModelProvider 管理全局模型状态并与 auth 联动。

**Depends on**: Phase 7（LLM Isolate 基础设施就绪）

**Requirements**: INFRA-04, MODEL-01, MODEL-02, MODEL-03, MODEL-04, MODEL-05, MODEL-06

**Success Criteria** (what must be TRUE):
1. 用户可在 ModelSetupPage 看到双模型下载卡片 — MiniCPM5-1B Q4_K_M（688MB，默认）和 Qwen3-0.6B Q8_0（610MB，轻量），标注"来源：ModelScope（魔搭社区）"，仅从 ModelScope 指定 URL 下载（使用 dio Range 请求断点续传）
2. 下载前自动磁盘空间预检（freeStorage ≥ fileSize × 1.2，不足弹窗"需要 X GB，可用 Y GB"），下载失败自动重试 3 次（指数退避 1s/2s/4s，仍失败展示错误 + 手动重试按钮）
3. 下载过程中显示实时进度条（百分比 + 已下载/总大小）+ 下载速度 + 预估剩余时间 + 暂停/继续/取消按钮，蜂窝网络下载前弹窗确认（connectivity_plus）
4. iOS 进后台自动暂停并保存 Range 偏移（SharedPreferences 持久化 `{url, downloadedBytes, totalBytes, tempPath}`），回前台自动 Range 续传，App 被杀后重启可恢复继续下载，界面提示"请保持 App 前台"
5. 下载完成后自动进行 SHA256 分块校验（50MB chunks），校验通过后 .tmp → 正式文件 atomic rename，已存在相同 SHA256 的模型自动跳过（去重）
6. ModelManager 可执行 load（内存预检 + LoadProgressEvent）、unload、generateStream（委托 LlamaEngine.create() 无状态 API）操作，单推理队列 + 引用计数 + lazy load（首次打开聊天页时加载）
7. ModelProvider（Riverpod Notifier）全局生命周期与 auth 联动（登录后可用，登出强制 unload + state reset），SharedPreferences 持久化模型配置（路径/名称 JSON）+ 全局 AI 开关（ai_enabled_pref）
8. ModelSetupPage 包含手动模式引导区（平台路径展示 + 复制按钮 + iOS 沙盒 Alert 风险说明 + >2GB 大文件内存风险弹窗 + 刷新扫描按钮）+ 已检测模型信息卡片 + 首次授权 Dialog（隐私声明 + [同意并启用]/[暂不使用]）

**Plans**: 8 plans (08-01 ModelDownloadRepository / 08-02 ModelStorageRepository / 08-03 DiskSpace precheck / 08-04 ModelManager / 08-05 ModelProvider+auth / 08-06 ModelSetupPage+DownloadCard / 08-07 ManualMode+Detected+FirstAuth / 08-08 Integration verify)
**UI hint**: yes

---

### Phase 9: AI Services — 上下文选择 + Prompt 构建 + 输出过滤

**Goal**: 构建 AI 智能回复的完整服务层 — 从消息上下文中智能选择相关消息（TF-IDF + 时间衰减 + Embedding 语义增强）、构建双模式 Prompt（含温度参数）、流式生成回复、过滤敏感词和格式化输出。所有服务层组件纯 Dart 实现，可通过 mock ModelManager 完整测试。

**Depends on**: Phase 8（模型已可加载和推理）

**Requirements**: SVC-01, SVC-02, SVC-03, SVC-04, SVC-05, SVC-06, SVC-07

**Success Criteria** (what must be TRUE):
1. DynamicContextSelector 从 Drift MessagesDao 读取消息，通过 TF-IDF 关键词提取 + 时间衰减加权筛选上下文，Embedding 语义搜索增强（all-MiniLM-L6-v2 GGUF ~23MB，从 ModelScope 下载；不可用时 fallback 纯 TF-IDF），私聊/群聊各取 20 条（群聊含 @提及），支持 TextOnlyContentExtractor 注入
2. SmartReplyService 支持双模式 Prompt 构建 — contextReply（temperature=0.7, presence_penalty=1.5）和 inputPolish + PolishStyle 子选项（temperature=0.8, presence_penalty=1.5），使用 `LlamaEngine.create()` 无状态 API（每次传入完整 `List<LlamaChatMessage>`，llamadart 内部自动应用 chat template），生成 Stream<List<SmartReplyCandidate>> 流式输出，maxTokens=128，stop words `["<|im_end|>", "\n\n\n"]`，结果缓存 TTL 5s
3. OutputFilter 过滤敏感词（AC 自动机，内置中文敏感词列表 ~500-1000 词）+ Unicode NFKC 归一化 + 输出格式解析（分隔符提取）+ 长度限制 + AI 标识注入
4. OOM 防护全链路生效 — 加载前预检（modelSize × 1.3 + 200MB 安全余量，不足弹窗显示精确数值）、运行时 2s 轮询监控（150MB 警告 / 80MB 临界）、OomBanner 可展示恢复按钮、设置页模型内存占用展示、手动导入大文件 >2GB 弹窗警告
5. SettingsPage 全局 AI 开关可启用/禁用所有 AI 功能，首次授权 Dialog（隐私声明："AI 在设备本地运行，不上传任何消息" + "AI 生成内容仅供参考"），状态持久化到 SharedPreferences
6. Tool Calling 框架基础设施就绪 — ToolDefinition 类型定义 + ToolHandler 接口 + per-request 工具传递管道（v1 仅框架，不实现具体 Tool）
7. 多模态地基就绪 — ContentExtractor 完整接口体系（TextOnlyContentExtractor 实现 + ImageContentExtractor/AudioContentExtractor 接口定义返回 placeholder）+ ModelCapability enum（textGeneration/imageUnderstanding/audioUnderstanding）+ modalityHints 注入 Prompt 预留

**Plans**: 8 plans (09-01 ModelManager双槽+Embedding Channel / 09-02 OutputFilter+敏感词库 / 09-03 Tool Calling框架+多模态地基 / 09-04 Embedding第3卡+model_info+scanner / 09-05 DynamicContextSelector / 09-06 SmartReplyService / 09-07 OomMonitor+OomBanner / 09-08 SettingsPage AI开关)
**UI hint**: yes

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 09-01 | SVC-01 | 1 | ModelManager 单槽→chat+embedding 双槽 + LlmEngineChannel.embed + embeddingEngineChannelProvider |
| 09-02 | SVC-03 | 1 | pubspec assets + aho_corasick + sensitive_words.txt + OutputFilter（AC过滤+NFKC+格式解析+长度+AI标识） |
| 09-03 | SVC-06, SVC-07 | 1 | Tool Calling 框架（Definition/Handler/Pipeline）+ ContentExtractor/ModelCapability/modalityHints |
| 09-04 | SVC-01 | 1 | Embedding 第3卡：model_info(minilm_embed) + model_scanner(isEmbedding) + ModelSetupPage 第3卡 |
| 09-05 | SVC-01 | 2 | DynamicContextSelector（TF-IDF+时间衰减+Embedding融合，fallback纯TF-IDF）依赖 09-01+09-04 |
| 09-06 | SVC-02 | 2 | SmartReplyService 双模式Prompt+流式聚合+缓存TTL5s+OutputFilter后处理 依赖 09-01+09-02 |
| 09-07 | SVC-04 | 1 | OomMonitor（2s轮询+三态）+ OomBanner（Container+colorScheme，恢复/关闭）+ 预检 |
| 09-08 | SVC-05 | 1 | SettingsPage AI开关区块（SwitchListTile+首次FirstAuthDialog）+模型内存条目+管理入口 |

---

### Phase 10: Smart Reply UI — SmartReplyBar + Provider + ChatPage 集成

**Goal**: AI 功能对用户可见 — SmartReplyBar 展示流式生成的智能回复建议，支持上下文回复/输入润色双模式切换，润色风格子选项，完整六状态 UI 映射，六场景取消链覆盖。ChatPage 和 SettingsPage 完成 AI 集成。

**Depends on**: Phase 9（AI 服务层就绪）

**Requirements**: UI-01, UI-02, UI-03, UI-04, UI-05, UI-06

**Success Criteria** (what must be TRUE):
1. SmartReplyBar 在 ChatPage 的消息列表和输入框之间展示，SegmentedButton 可切换上下文回复/输入润色模式，润色模式下显示风格子选项 Chips（更正式/更简洁/更友好），水平滚动 ActionChip 列表
2. AI 回复以流式逐字展示（typing 动画光标 + "AI 推理中..."提示文本），六种状态正确映射（Idle → Loading → Loaded-Streaming → Loaded-Ready / Error / Unavailable），AnimatedSize 平滑收缩，横屏适配正常
3. 所有 AI 生成内容底部固定显示 "[AI] 由 AI 生成，仅供参考" 标识行，用户点击 Chip 填入输入框时不带 [AI] 前缀（人工确认后发送）
4. ChatPage 集成 OomBanner（顶部持久警告覆盖层）+ SmartReplyBar 插入 ListView 和 ChatInputBar 之间，ChatInputBar 公开 `TextEditingController get controller` getter，键盘弹出时 Scaffold 自动 resize 推挤 Column 子项
5. SettingsPage 新增 AI 全局开关（平台不支持时置灰并标注原因）+ 模型信息展示（名称/大小/量化/后端/内存占用/状态）+ 模型管理入口 → ModelSetupPage
6. 取消链六场景全部覆盖 — ChatPage.dispose → 取消（保留模型已加载，unload 仅全局退出时由 auth 负责）/ 新消息到达 → 取消 + debounce 重生成 / 输入焦点 → 取消 / 进后台 → 暂停保留 KV Cache / 超时 30s → 取消 / 用户发消息 → 取消
7. KV Cache 复用 — 依赖 llama.cpp 内部自动优化（相同 prompt 前缀自动复用 KV Cache），SmartReplyService 每次传入完整上下文（LlamaEngine.create() 无状态模式），不对 Cache 做显式管理

**Plans**: 6 plans (10-01 SmartReplyProvider / 10-02 SmartReplyBar / 10-03 取消链六场景 / 10-04 KV Cache 复用 / 10-05 ChatPage 集成 / 10-06 SettingsPage 微调)
**UI hint**: yes

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 10-01 | UI-01, UI-05, UI-06 | 1 | SmartReplyProvider（Notifier.autoDispose.family）：六状态 sealed state + watch chatNotifier + 300/500ms debounce + 取消链 + 空输入短路 + 群聊昵称适配 + 单测 |
| 10-02 | UI-02 | 1 | SmartReplyBar（SegmentedButton 模式 / Wrap+ChoiceChip 润色 / SingleChildScrollView+ActionChip / AnimatedSize / 流式逐字+闪烁光标 / [AI] 标签行 / OrientationBuilder 横屏）+ widget 测试 |
| 10-03 | UI-05 | 1 | 取消链六场景单测（dispose/新消息/失焦/进后台/超时30s/发消息 → cancel()→Idle，无幽灵态）依赖 10-01 |
| 10-04 | UI-06 | 1 | KV Cache 复用契约测试（UI 零 cache 管理；复用 llama.cpp reusePromptPrefix）依赖 10-01 |
| 10-05 | UI-03 | 2 | ChatPage 集成：OomBanner 顶部 + SmartReplyBar 插 ListView 与 ChatInputBar 间 + ChatInputBar controller getter + chatInputControllerProvider + 键盘 resize + widget 测试，依赖 10-01/10-02 |
| 10-06 | UI-04 | 2 | SettingsPage 模型信息 subtitle 多字段（metaLine/backend/状态）+ 置灰保留 + widget 测试，依赖 10-01/10-02 |

---

### Phase 11: Quality & Compliance — 测试 + 审查 + AIGC 合规

**Goal**: 全面质量保障 — 单元测试覆盖核心服务层、Widget 测试覆盖 SmartReply 面板五态（Idle/Loading/Ready/Error/Unavailable，bar 内容组件 + 半屏面板）、Golden 测试验证输出格式约束、代码审查覆盖 AI 自包含子模块（lib/features/ai/）、AIGC 合规标注完整。

**Depends on**: Phase 10（全部功能已实现）

**Requirements**: QUAL-01, QUAL-02, QUAL-03, QUAL-04, QUAL-05

**Success Criteria** (what must be TRUE):
1. 单元测试通过 — DynamicContextSelector（TF-IDF + 时间衰减 + 消息筛选）、OutputFilter（敏感词过滤 + 格式解析）、SmartReplyService（双模式 Prompt + token 聚合，使用 Fake ModelManager 返回固定 token 序列）。注：ModelScanner（GGUF header 解析 + SHA256 校验）位于 lib/features/model_management/（D-01 明确排除），不纳入 Phase 11 测试/审查范围，其单测属 Phase 8 资产。
2. Widget 测试通过 — SmartReply 面板五态 UI 切换（bar 内容组件 + 半屏面板）、模式切换（contextReply ↔ inputPolish）、润色风格子选项、点击候选卡片 → fillText + 面板保持打开（已由 smart_reply_panel_test 断言）、AnimatedSize 收缩
3. Golden 格式验证测试通过 — 固定对话输入 → 验证输出格式约束（条数 2-3 条、每行非空、不含编号、不含解释文字、包含预期关键词模式 regex）+ 验证 llamadart 自动 chat template 正确应用；不验证精确文本内容（LLM 输出非确定性）
4. 代码审查完成 — AI 自包含子模块（lib/features/ai/，28 文件）审查通过，REVIEW.md 生成，关键/严重问题已修复（跨模块 AI 集成改动不纳入本阶段审查边界）
5. AIGC 合规 — 面板底部固定 "[AI] 由 AI 生成，仅供参考" 标识行（SmartReplyAiTag）+ 用户点击候选填入输入框不带 [AI] 前缀 + 首次授权 Dialog（model_management/ui/dialogs/first_auth_dialog.dart）+ 敏感词过滤（符合《人工智能生成合成内容标识办法》2025-09-01 生效）

**Plans**: 4 plans (11-01 QUAL-01/02 测试基线+双 UI 缺口补强 / 11-02 QUAL-03 Golden 格式验证 / 11-03 QUAL-05 AIGC 合规断言 / 11-04 QUAL-04 代码审查+REVIEW.md+修复)

| Plan | Requirement | Wave | Description |
|------|-------------|------|-------------|
| 11-01 | QUAL-01, QUAL-02 | 1 | 确认 `lib/features/ai/` 既有单测全绿（排除 ModelScanner，D-01）+ 补强 QUAL-02 双 UI（bar+panel）点候选保持打开与 AnimatedSize 收缩断言 |
| 11-02 | QUAL-03 | 1 | 新建 `smart_reply_format_test.dart`（原 `smart_reply_golden_test.dart`，已重命名为行为/格式断言单测以区别于像素 golden 测试）：Fake ModelManager 固定 token 注入 SmartReplyService，断言格式约束（2-3 条/非空/无编号/无解释/关键词 regex/chat template 应用），不验证精确文本（D-04） |
| 11-03 | QUAL-05 | 1 | 新建 `aigc_compliance_test.dart`：固化四项合规断言（标识常驻 / 填入不带 [AI] 前缀 / 首次授权 Dialog 隐私声明 / OutputFilter 敏感词打码） |
| 11-04 | QUAL-04 | 2 | 审查 `lib/features/ai/` 28 文件 + 生成 REVIEW.md + 修复关键/严重问题（D-01 排除跨模块），含 checkpoint:human-verify 确认修复优先级 |

---

## 进度总览

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 1. 基础设施 | — | ✅ 完成 | v1.0 |
| 2. 核心功能 | 9/9 | ✅ 完成 | v1.0 |
| 3. 群聊 | 4/4 | ✅ 完成 | v1.0 |
| 4. 体验优化 | 0/6 | ⬜ 部分完成 | — |
| 5. 测试发布 | 0/5 | ⬜ 未开始 | — |
| 6. 收尾 | 0/1 | ⬜ 未开始 | — |
| 7. Foundation | 4/4 | ✅ Completed | v1.1 |
| 8. Model Management | 8/8 | ✅ Completed | v1.1 |
| 9. AI Services | 8/8 | ✅ Completed | v1.1 |
| 10. Smart Reply UI | 6/6 | ✅ Completed | v1.1 |
| 11. Quality & Compliance | 4/4 | ✅ Completed | v1.1 |
| 12. THEME 令牌层+视觉回归 | 5/5 | ✅ 完成 | v1.2 |
| 13. CORE 核心导航组件 | 7/7 | ✅ 完成 | v1.2 |
| 14. GROUP 分组容器 | 0/3 | ⬜ 未开始 | — |
| 15. CTA 与回弹 | 3/3 | ✅ 完成 | v1.2 |
| 16. DIALOG 弹窗与抽屉 | 0/5 | ⬜ 未开始 | — |
| 17. PROGRESS 进度与横幅 | 1/3 | In Progress|  |
| 18. INJECT 主题注入与图标迁移 | 0/2 | ⬜ 未开始 | — |
| 19. ROUTE 路由级注入与过渡 | 0/3 | ⬜ 未开始 | — |
| 20. WRAPUP 收尾与文档 | 0/4 | ⬜ 未开始 | — |
