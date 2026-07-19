# Requirements — v1.2 Aurora UI 重构（极光暗色视觉契约统一）

> 里程碑目标：建立全局一致的极光暗色视觉契约（颜色 / 形状 / 间距 / 动效 / 状态同源），
> 消除 v1 组件间色差与私有实现散落，业务层 100+ 文件迁移到统一组件库。
> 计划源：`.codebuddy/plans/aurora-ui-redesign-plan.md`（Phase 0→8）。
> 研究：`research/SUMMARY.md`（Stack / Features / Architecture / Pitfalls）+ `research/GAPS.md`（遗漏补充，11 项确认）。

## 设计原则（验收基调）

- **P1 Surface 同源**：Scaffold 与 tile 同色，禁用 `withValues(alpha: 0.5)` 半透明 trick
- **P2 分层靠 gap 不用半透明**：section 之间靠 `AppSpacing.gap*` 隔开
- **P3 圆角归属由调用方声明**：`NebulaGroup` 接管 `isFirstInGroup/isLastInGroup`
- **P4 Glow 是焦点态不是底色**：仅主 CTA / 选中 / 焦点 / 反馈态用 `AppElevation.glow`
- **P5 入场用 Entrance 不用 flutter_animate**，且必须尊重 `prefers-reduced-motion`
- **P6 Light/Dark parity**：所有组件与 `AuroraColors` 注入在 `ThemeMode.light` 与 `ThemeMode.dark` 下均须正确渲染

---

## 活跃需求（Active）

### 主题令牌层（THEME — 计划 Phase 0）

- [ ] **THEME-01**: 新增 `AuroraColors` ThemeExtension（`copyWith`/`lerp` + dark/light 常量），承载 `seedDeep`/`aurora`/`auroraGradient`/`onDeep`/`barrier` 等品牌私有色
- [ ] **THEME-02**: 新增 `AppShape` token（`dialog`/`sheet`/`drawer`/`tabPill` 圆角工厂），抽离 `app_theme` 散落的 28dp 圆角
- [ ] **THEME-03**: 新增 `AppText` 语义工厂（`link`/`error`/`muted`/`label`），消除散落 `TextStyle.copyWith`
- [ ] **THEME-04**: 新增 `AppOpacity` token（glow/overlay 等 alpha 档），替代 `withValues(alpha: 0.3-0.5)` 硬编码
- [ ] **THEME-05**: 新增 `AppIconSize` 8 档 token（xs14→display64）
- [ ] **THEME-06**: 新增 `NebulaIcon` 工厂 + `NebulaIconSet` 语义化快捷（默认 size/color 走 `IconTheme.of`）
- [ ] **THEME-07**: `app_theme.dart` 补全 `IconTheme` 家族规则（appBar/iconButton/chip/listTile/bottomNav）+ **M3 `navigationBarTheme` 的 iconTheme**（详见 THEME-09）
- [ ] **THEME-08**: `CardTheme` 收敛为满 alpha `surfaceContainer`（去半透明 card 行为）
- [ ] **THEME-09**: `app_theme.dart` 新增 `navigationBarTheme: NavigationBarThemeData`（控制 M3 `NavigationBar` 选中 indicator + 选中/未选中 icon/label 颜色；暗色 `transparent` indicator 让极光渐变透出，light 走 `scheme.surface`）。注：现有 `bottomNavigationBarTheme`（legacy `BottomNavigationBar`）保留至业务全迁 `NebulaNavigationBar`
- [ ] **THEME-10**: `app_theme.dart` 补 5 项 ComponentTheme：`tabBarTheme`（与 `NebulaAppBar.bottom` TabBar 对齐）、`tooltipTheme`（aurora tooltip 背景/文字）、`popupMenuTheme`/`menuTheme`（menu 背景与 `NebulaSheet.menu` 一致）、`textSelectionTheme`（aurora 文本选中色，替代 `scheme.primary` 默认）、`splashFactory`/`highlightColor`（aurora ink ripple 取代默认灰 ripple）

### 视觉回归门禁（VISREG — 计划 Phase 0，BLOCKER）

- [ ] **VISREG-01**: 引入 `golden_toolkit` 依赖，建立自动视觉回归 gate：
  - Phase 0 第一件事：归档 `docs/_ui_baseline/before-v2/`（7+ 关键页：首页/会话/好友/设置/启动/登录/ai_assistant/chat）golden 基线
  - 每个 phase 收尾补对应 golden 测试；CI 跑 `flutter test --update-goldens` 生成的 `after-v2/` 与 `before-v2/` 像素 diff，0 意外差异方可合并
  - 注：此决策使 STACK 研究「0 新依赖」结论改为「引入 golden_toolkit 单一依赖」，因 G1 为 BLOCKER，用户已拍板

### 可访问性（A11Y — 跨 Phase）

- [ ] **A11Y-01**: 所有新增/抽取组件（`NebulaAppBar`/`NebulaGroup`/`NebulaAvatar`/`NebulaIcon`/`NebulaDialog`/`NebulaSheet`/`NebulaChatBanner` 等）+ `AuroraColors` 注入，**必须在 `ThemeMode.light` 与 `ThemeMode.dark` 下各跑一次 widget test**，断言不抛出、关键色值取自对应 brightness 的 ColorScheme/Extension（贯穿 Phase 0→8）
- [x] **A11Y-02**: `Entrance` / `TopBanner` 入场动画 / `AppMotion` 驱动的入场容器 / `NebulaScaffold`/`NebulaAppBar` 滚动渐入 hairline，在 `MediaQuery.disableAnimations == true` 时**降级为无动画/瞬时完成**（不跳过内容渲染）
- [ ] **A11Y-03**: 对 aurora-on-dark 文本/图标 token（`onDeep`/`onDeepMuted`/`aurora`/`tertiary` 等）建立**对比度检查清单**：title/body ≥ 4.5:1，次要文字 ≥ 3:1；在暗色 `seedDeep` 背景上实测（不扩 AuroraColors 语义 token，复用 `scheme.error`/`tertiary`）
- [ ] **A11Y-04**: 关键列表/对话/设置页组件在 `textScaler: 1.5`/`2.0` 下不出现文字截断/布局崩塌；`AppText` 工厂不强制固定 `fontSize`

### 核心导航组件（CORE — 计划 Phase 1）

- [ ] **CORE-01**: 抽 `NebulaAppBar`（hairline 渐入 + 暗色透明背景 + `scrollOffset` 注入），替换散落 stock `AppBar`
- [ ] **CORE-02**: 抽 `NebulaNavigationBar`（aurora 选中 pill），替换 `home_page._AuroraTabPill` 内联 `NavigationBar`
- [ ] **CORE-03**: `NebulaScaffold.onDrawerChanged` 联动 `SystemNavigator.setFrameworkHandlesBack`（修复 Android predictive back 抽屉返回）
- [ ] **CORE-04**: 抽 `NebulaAvatar`（头像 + primary glow 唯一来源），迁移 7+ 文件 `Container+CircleAvatar` 私有实现
- [ ] **CORE-05**: 抽 `NebulaLogo`（极光 Logo 块），替换 `login_page` 100×100 私有块
- [ ] **CORE-06**: 业务页迁移到 `NebulaAppBar`（ai_assistant_page / character_create_page / chat_page 4 处 / register_page / login_page）
- [ ] **CORE-07**: 抽 `NebulaSegmented<T>(tabs, selected, onChanged)` 统一 `smart_reply_bar._ModeSegmented`/`._ModeTab` 直角分段控件；按需配置 `segmentedButtonTheme` 或内部自管直角样式（从 Future/Deferred 提升，计划 §零/§三点五 标 P1 必抽）
- [ ] **CORE-08**: `NebulaAvatar` 增设可选 `presence`/`onlineDotColor`（或独立 `NebulaPresenceDot`），统一 contact 头像在线绿点颜色（当前散落未定义 token）。注：`AppBadge` 保持私有实现（YAGNI，仅补 A11Y-01 light parity）

### 分组容器（GROUP — 计划 Phase 2）

- [ ] **GROUP-01**: 新增 `NebulaGroup` 容器（`color` 满 alpha 或 null 透明 + `gap` + 自动圆角归属），落实 P1 同源
- [ ] **GROUP-02**: `NebulaListTile.groupColor` 标 `@Deprecated`，调用方迁移到 `NebulaGroup`
- [ ] **GROUP-03**: 14+ 调用方一次性迁移（`conversation_list_page` / `group_list_page` / `friend_request_page` / `add_friend_page` / `user_search_delegate` / `group_info_content` / `contact_select_list` / `settings_page` / `log_viewer_page` / `create_group_page` / ai_assistant 3 处 P0 调用方等）

### CTA 与回弹（CTA — 计划 Phase 3）

- [ ] **CTA-01**: 抽 `NebulaPrimaryCta`（36×36 极光渐变 + 按下 0.95 spring），替换 `home_page._HomeCreateCta`
- [ ] **CTA-02**: 抽 `NebulaIconCta`（支持 `shape: circle|roundedRect` + 命名 size + 弹簧回弹），替换 `chat_input_bar`/`ai_input_bar` 发送按钮
- [ ] **CTA-03**: `chat_input_bar` 与 `ai_input_bar` 发送按钮同步迁移到 `NebulaIconCta`（避免二次返工）

### 弹窗与抽屉（DIALOG — 计划 Phase 4）

- [ ] **DIALOG-01**: `NebulaDialog` 抽 `_DialogActions` helper 去重 + 新增 `NebulaDialog.list` + `input` 加 `multiline`
- [ ] **DIALOG-02**: `NebulaSheet` 抽 `_NebulaSheetScaffold` + 新增 `NebulaSheet.search`
- [ ] **DIALOG-03**: 抽 `NebulaSheet.draggableHalfPanel`，迁移 `smart_reply_panel._SmartReplySheet` / `character_picker`
- [ ] **DIALOG-04**: 业务弹窗迁移（`character_picker._showRoleActions` → `NebulaSheet.menu`；`first_auth_dialog` / `download_confirm_dialogs` → `NebulaDialog`）
- [ ] **DIALOG-05**: 所有 `showModalBottomSheet` 调用方（含 `NebulaSheet` 内部 helper）显式传 `barrierColor: AuroraColors.barrier`（暗色 20% 黑，与 dialog 一致），因 `BottomSheetThemeData` 无此字段

### 进度与横幅（PROGRESS — 计划 Phase 5）

- [x] **PROGRESS-01**: 合并 `AppRefreshIndicator`+`NebulaListView`+`RefreshableListView` 为 `NebulaRefreshable`，旧组件标 `@Deprecated`
- [x] **PROGRESS-02**: 抽 `NebulaChatBanner`（syncError / historyLoading / historyError），迁移 `chat_page` 3 个私有 banner
- [x] **PROGRESS-03**: 收敛 `model_loading_overlay`（复用 `LoadingBarrier`）、`smart_reply_panel._SpinningRefreshIcon`（改用 `RefreshButton`）

### 主题注入与图标迁移（INJECT — 计划 Phase 6）

- [ ] **INJECT-01**: `AppTheme._build` 注入 `AuroraColors` ThemeExtension（dark/light）
- [ ] **INJECT-02**: core widget（`app_glow`/`nebula_background`/`empty_state`/`nebula_navigation_bar` 等）改走 `Theme.of(context).extension<AuroraColors>()`
- [ ] **INJECT-03**: 业务层图标迁移到 `NebulaIcon`：约 **30+ 处显式 `Icon(Icons.x, color:, size:)` 构造** + 约 20 处间接（`ListTile.leading` / `IconButton.icon` 包装 / `Icon(Icons.x)` 无 size）；全仓含 `Icon(` 的文件共 58 个（含测试）。计划 §零.8「77+」与 §3.17.5「30+/50+」自相矛盾，以代码 grep 为准（显式 23 处）
- [ ] **INJECT-04**: 修 P0 错色（`main.dart:257` onDeep / `download_confirm_dialogs:207` warning）
- [ ] **INJECT-05**: 业务 widget 禁止 import `app_colors.dart`（仅 token 文件自身保留）

### 路由级注入与过渡（ROUTE — 计划 Phase 7）

- [x] **ROUTE-01**: `AppInputVariant.authDark` 路由级注入（上提 login/register，消除页内双重 Theme）
- [x] **ROUTE-02**: 抽 `AppRouteTransitions.sharedAxis()` + 把 `_PredictiveSlidePageTransitionsBuilder` 抽到独立文件
- [x] **ROUTE-03**: chat 路由 `CustomTransitionPage` 内联改工厂调用；iOS/macOS 改 `CupertinoPageTransitionsBuilder`（修 macOS 触控板侧滑）

### 收尾与文档（WRAPUP — 计划 Phase 8）

- [ ] **WRAPUP-01**: 抽 `AppRootShell` / `AppSplashPage` / `AppErrorPage` / `AuroraOrbitGlyph`，`main.dart` 仅留业务逻辑
- [ ] **WRAPUP-02**: 更新 `docs/material3-design.md` / `docs/recent-decisions.md` / `CODEBUDDY.md`（组件禁用清单、AuroraColors/AppColors 约定、新组件说明）
- [ ] **WRAPUP-03**: 归档 `docs/_ui_baseline/after-v2/` 截图（首页 / 会话 / 好友 / 设置 / 启动 / 登录 / ai_assistant / chat）+ 对应 golden 测试
- [ ] **WRAPUP-04**: `main_test` 集成测试 + 启动页 / 错误页 / root shell widget 测试

---

## 未来需求（Future / Deferred）

- **NebulaDrawer**：当前仅 `ContactsDrawerPage` 1 个使用，v3 再做（计划 §5.2）
- **NebulaMessageBubble.ai/.user 统一接口**：chat + ai_assistant 气泡接口对齐（计划 P2 建议，按需）
- **NebulaInlineChip / NebulaContactTile**：系统性抽离候选项（部分已规划 Phase 1 后）
- ~~**NebulaSegmented**：已从 Deferred 提升为活跃 REQ CORE-07（计划 §零/§三点五 标 P1 必抽）~~

## 范围外（Out of Scope — 计划 §5.2 豁免）

- **Glass / BackdropFilter**（`AppGlow.GlassSurface`）：v1 零调用，v2 不启用
- **flutter_animate 全量替换**：仅新增入场用 Entrance，不重写现有调用
- **渐变 Card / 渐变 Chip**：保持 M3 stock
- **自定义 Tooltip / SnackBar**：v1 已用 stock M3（tooltip 视觉由 THEME-10 `tooltipTheme` 统一，不改结构）
- **图标库切换**（Material Icons → 自定义 SVG 字体）：独立设计系统决策
- **新视觉变体**：chip/card 渐变等保持 M3
- **AuroraColors error/warning/success 独立 token**：A11Y-03 决定不扩，复用 `scheme.error`/`tertiary`

---

## 验收锚点（来自计划 §6 + GAPS 补充，供 roadmapper 映射成功标准）

- `flutter analyze` 0 error / 0 warning
- `flutter test` 全过：1027 现有 + 新增 ≥ 90（含 golden / light parity / reduced-motion / navigationBar / segmented 测试）
- `grep "groupColor: surfaceContainerLow"` 返回 0
- `grep "Icon(Icons." lib/features lib/main.dart` 返回 0（除 `nebula_icon.dart`）
- `grep "import '.../app_colors.dart';"` 业务 widget 仅剩 token 文件
- `main.dart` 行数减少 ≥ 200
- `VISREG-01` golden gate：`docs/_ui_baseline/before-v2/` 已归档，`after-v2/` 像素 diff 0 意外差异
- `A11Y-01`：每个抽取组件均有 light + dark widget test
- `A11Y-02`：reduced-motion 下内容可见、动画时长≈0
- `A11Y-03`：aurora-on-dark 文本/图标 token 对比度清单达标（title/body ≥ 4.5:1，次要 ≥ 3:1）

## 可追溯性（Traceability）

> 由 roadmapper 填充：每行 REQ-ID → 对应 Phase / GSD phase 编号。

| REQ-ID | Phase（计划） | GSD Phase |
|--------|--------------|-----------|
| THEME-01..10 | Phase 0 | 12 |
| VISREG-01 | Phase 0 | 12 |
| A11Y-01..04 | 跨 Phase 0→8 | 12→20 |
| CORE-01..08 | Phase 1 | 13 |
| GROUP-01..03 | Phase 2 | 14 |
| CTA-01..03 | Phase 3 | 15 |
| DIALOG-01..05 | Phase 4 | 16 |
| PROGRESS-01..03 | Phase 5 | 17 |
| INJECT-01..05 | Phase 6 | 18 |
| ROUTE-01..03 | Phase 7 | 19 |
| WRAPUP-01..04 | Phase 8 | 20 |

---

*Requirements defined: 2026-07-18 for milestone v1.2 Aurora UI 重构*
*Supplemented by gap analysis (GAPS.md): +11 REQ (THEME-09/10, VISREG-01, A11Y-01..04, CORE-07/08, DIALOG-05), INJECT-03 计数修正，NebulaSegmented 提升出 Deferred — 共 49 REQ*
