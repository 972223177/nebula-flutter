---
gsd_state_version: 1.0
milestone: v1.2
milestone_name: Aurora UI 重构
status: executing
last_updated: "2026-07-19T11:23:09.931Z"
last_activity: 2026-07-19 — Phase 19 ROUTE 执行完成（3/3 plans）：19-01 authDark 路由级注入（_authPage + _AuthThemePage） + 19-02 AppRouteTransitions.sharedAxisChat 工厂 + PredictiveSlide 公开化 + 19-03 iOS/macOS CupertinoPageTransitionsBuilder。flutter analyze 零错误。
progress:
  total_phases: 9
  completed_phases: 4
  total_plans: 23
  completed_plans: 17
  percent: 51
---

# 项目状态

## 当前阶段

阶段：**v1.2 进行中（Phase 12/13 已完成并提交，Phase 15 已执行，Phase 17 已执行）**
状态：**v1.1 已归档（2026-07-12）** — 5 个阶段（Phase 7–11）全部完成，29 个需求全部交付，30/30 plans 已 disk-complete。**v1.2 Aurora UI 重构**共 9 个 phase（12–20），已落地 Phase 12（THEME 令牌层）、Phase 13（CORE 核心导航组件）、Phase 15（CTA 与回弹）、Phase 17（PROGRESS 进度与横幅）并均已 git 提交。

## Phase 进度总览

| Phase | Plans | 完成 | 状态 |
|:-----:|:-----:|:---:|:----:|
| 7 Foundation | 4 | ✅ 4/4 | Completed |
| 8 Model Management | 8 | ✅ 8/8 | Completed |
| 9 AI Services | 8 | ✅ 8/8 | Completed |
| 10 Smart Reply UI | 6 | ✅ 6/6 | Completed |
| 11 Quality & Compliance | 4 | ✅ 4/4 | Completed |
| 12 THEME 令牌层+视觉回归 | 5 | ✅ 5/5 | Completed (committed da676dc) |
| 13 CORE 核心导航组件 | 7 | ✅ 7/7 | Completed (committed 3d9634d) |
| 15 CTA 与回弹 | 3 | ✅ 3/3 | Executed (22 tests green, analyze clean) |
| 17 PROGRESS 进度与横幅 | 3 | ✅ 3/3 | Executed (17 tests green, analyze clean) |
| 19 ROUTE 路由级注入与过渡 | 3 | ✅ 3/3 | Executed (analyze clean) |

## 执行进度

### v1.0 已完成

- Phase 1–3: ✅ 完成
- Phase 4–6: ⬜ 部分完成/未开始

### v1.1 已完成（已归档）

- Phase 7: Foundation — 平台检测 + LLM Isolate 基础设施 + 平台不支持处理 (INFRA-01/02/03/05)
- Phase 8: Model Management — 模型下载 + 加载 + 生命周期 (INFRA-04, MODEL-01~06)
- Phase 9: AI Services — 上下文选择 + Prompt 构建 + 输出过滤 + OOM 防护 (SVC-01~07)
- Phase 10: Smart Reply UI — SmartReplyBar + Provider + ChatPage 集成 (UI-01~06)
- Phase 11: Quality & Compliance — 测试 + 审查 + AIGC 合规 (QUAL-01~05)

## 质量门

- ✅ `flutter analyze` — 绿（07-01 验收通过，零错误；07-02 全部新文件零错误；07-03 llm/ 目录零错误。**注意**：全局 `flutter analyze` 报告 7 个 pre-existing 错误在 test/features/ai/data/aigc_compliance_test.dart 和 test/features/model_management/model_setup_page_test.dart，与本计划无关）
- ✅ `flutter test` — 已验证（core/widgets 141 全绿，Phase 17 新测试 17/17 全绿）

## Current Position

Phase: 19 ROUTE (completed; Phase 12/13 closed & committed, Phase 15/17/18/19 executed)
Plan: —
Status: v1.2 in progress — Phase 12 ✅ committed (da676dc); Phase 13 ✅ committed (3d9634d); Phase 15 ✅ executed; Phase 17 ✅ executed; Phase 18 ✅ executed (18-01 AuroraColors 扩充 6 字段 + 18-02 迁移 9 文件 + 3 comment-only 清理, 11 测试全绿, flutter analyze 0 error); Phase 19 ✅ executed (3/3 plans: authDark 路由注入 + AppRouteTransitions + Cupertino 过渡, flutter analyze 0 error)
Last activity: 2026-07-19 — Phase 19 ROUTE 执行完成（3/3 plans）：19-01 authDark 路由级注入（_authPage + _AuthThemePage，login/register 移除页内 Theme wrapper）+ 19-02 AppRouteTransitions.sharedAxisChat 工厂 + PredictiveSlide 公开化（route_transitions.dart）+ 19-03 iOS/macOS CupertinoPageTransitionsBuilder。flutter analyze 零错误。

## 关键变更记录

- 2026-07-19: Phase 18 INJECT 执行完成（2/2 plans）：Wave 1 (18-01) AuroraColors 扩充 6 字段（seed, onAurora, success, warning, info, danger）+ fromPalette/copyWith/lerp 同步更新 + 5 新测试；Wave 2 (18-02) 5 features + 4 core widgets 迁移至 auroraColors! 扩展，3 comment-only 确认无 import。dart analyze 零 ERROR，11 测试全绿。AppColors 全量字段现可经 ThemeExtension 消费。
- 2026-07-19: Phase 17 PROGRESS 执行完成（3/3 plans）：Wave 1 (17-01+17-02) NebulaRefreshable 合并 + NebulaChatBanner 4 类型枚举驱动；Wave 2 (17-03) LoadingBarrier + RefreshButton 收敛。git mv nebula_list_view→nebula_refreshable，RefreshableListView 删除，AppRefreshIndicator @Deprecated。chat_page 4 私有 banner 替换为 NebulaChatBanner。OomBanner/ModelLoadingOverlay 删除。Banner 入场动画 SlideTransition(150ms)+FadeTransition(250ms)+AnimatedSize，尊重 reduced-motion。17 测试全绿，flutter analyze 零错误。

- 2026-07-19: Phase 15 CTA 与回弹执行完成（3/3 plans）：NebulaSpringEffect（SpringSimulation 物理弹簧）+ AppMotion.defaultSpring + NebulaPrimaryCta（36×36 auroraGradient）+ NebulaIconCta（active/disabled/sending 三态）+ home_page/chat_input_bar/ai_input_bar 三处迁移 + AppMotion 单测 + CTA golden 基线。22 测试全绿，flutter analyze 零错误。AppColors.auroraGradient 硬编码从两输入栏消除。

- 2026-07-19: Phase 12/13 已提交（git）：Phase 12 = commit da676dc（THEME 令牌层 + 视觉回归门禁，75 测试全过）；Phase 13 = commit 3d9634d（CORE 核心导航组件，7/7 plans，13-03.3 真机验证通过，13 审查 4 WARNING 闭环，26 核心组件测试 + 98 基线全绿）。v1.2 进度推进至 2/9 phase。
- 2026-07-19: Phase 13 审查闭环（WR-01~04）：NebulaTabPill/EmptyState 补 AuroraColors 扩展 + 令牌 fallback（零硬编码，沿用 phase12 基建）；NebulaAppBar doc 与实现对齐；ConversationTile 抽 formatConversationTime 纯函数修负周差陷阱 + 7 例边界单测。13-REVIEW.md 门禁翻 PASS。
- 2026-07-18: Phase 12（THEME 令牌层 + 视觉回归门禁）已 code-complete（12-01~12-05，75 个新测试全过，flutter analyze 绿），改动均在工作树、未提交、未归档。VISREG-01 的 before-v2 基线按 fallback 渲染「代表性占位子树」，经逐页对比与真实页偏差较大（6/8 张严重）；真实化 golden（用真实页面 widget 树替换占位子树）已作为 **Phase 12 Follow-up** 记入 ROADMAP.md（状态 planned，推荐组件级 golden 方案 B），后续执行。
- 2026-07-18: Phase 12 补完接线（12-06）达成 — gsd-audit-milestone 初判「部分达成」（新令牌在业务层零引用=死令牌）后，补完 core/widgets（nebula_sheet 圆角→AppShape.sheet、app_badge 圆角→AppShape.medium）+ 业务层 11 文件接入 AppIconSize/AppOpacity/AuroraColors，消除死令牌；flutter analyze 零 ERROR、64 门禁测试（theme52+visreg8+a11y4）全绿，零视觉变化。Phase 12 现达成 DoD，待归档。
- 2026-07-08: Phase 9 AI Services 执行完成（8/8 plans）— 09-01 OutputFilter（敏感词 AC 自动机）/09-02 Prompt 构建 /09-03 ToolCalling 框架 + 多模态 ContentExtractor + ModelCapability /09-04 流式输出过滤 /09-05 DynamicContextSelector（TF-IDF+时间衰减+embedding 余弦，纯 TF-IDF 兜底）/09-06 SmartReplyService（contextReply/inputPolish 双模式 + 缓存）/09-07 OomMonitor（2s 轮询三态 + getAvailableMemoryBytes 平台抽象 + OomBanner）/09-08 SettingsPage AI 开关区块（SwitchListTile + 内存占用 + 模型管理入口）。新增 Provider：dynamicContextSelectorProvider / smartReplyServiceProvider / outputFilterProvider / oomMonitorProvider。新增 7 个测试文件共 35 用例全绿（`flutter test test/features/ai/ test/features/settings/`）。下一步：Phase 10 Smart Reply UI（SmartReplyBar + ChatPage 集成 OomBanner）。
- 2026-07-08: Phase 9 AI Services 上下文采集完成（6 灰区锁定）— 09-CONTEXT.md + 09-DISCUSSION-LOG.md。关键决策：Embedding 模型作 ModelSetupPage 第 3 张下载卡（kModelScopeModels 增 all-MiniLM-L6-v2）；ModelManager 改造为 chat+embedding 双槽（D-02，改 Phase 8 单槽）；语义增强门控于 Embedding 下载（纯 TF-IDF 兜底）；Phase 9 交付 OomBanner + SettingsPage AI 开关（Phase 10 集成）；服务层落位独立 lib/features/ai/ feature；敏感词库走 assets/sensitive_words.txt（AC 自动机）。下一步：`/gsd:plan-phase 9`
- 2026-07-08: Phase 9 规划完成 — 8 plans（Wave 1: 09-01~09-04, 09-07, 09-08 / Wave 2: 09-05, 09-06），覆盖 SVC-01~07 全需求。5 项 [待决议] 已落定默认值：A=penalty:1.5 近似 presencePenalty（channel 层统一应用）；B=aho_corasick ^2.0.0；C=系统可用 RAM 口径（<150MB 警告/<80MB 临界）；D=content 正则解析 @提及+注入 self 昵称；E=半衰期 7 天 + α=0.4/β=0.3/γ=0.3。下一步：`/gsd:execute-phase 9`
- 2026-07-08: Phase 8 Model Management 执行完成（8/8 plans）— 08-06 ModelSetupPage+DownloadCard+三 Dialog、08-07 ModelScanner/ManualModeGuide/DetectedModelCard/FirstAuthDialog、08-08 合并 Provider 注册 + 质量门（analyze 绿 + model_management 53 测试全绿）；二审 13 项问题修复已写入 08-VERIFICATION-REVIEW.md（passed）
- 2026-07-07: v1.1 ROADMAP.md 重建 — 5 个阶段（Phase 7–11），29 个需求 100% 覆盖，依赖链：Foundation → Model Management → AI Services → Smart Reply UI → Quality & Compliance
- 2026-07-07: v1.1 REQUIREMENTS.md traceability 更新 — 29 个需求全部映射到 Phase 7–11
- 2026-07-06: Milestone v1.1 启动，research 阶段完成（SUMMARY.md，置信度 HIGH）

## Operator Next Steps

- Start the next milestone with /gsd-new-milestone

## Deferred Items

Items acknowledged and deferred at milestone close on 2026-07-12（user 选择 Acknowledge + 回填路径）:

| Category | Item | Status |
|----------|------|--------|
| quick_task | fix-conn02-envelope-boundary | unknown（2026-06-19，v1.1 范围外历史项）|
| uat_gap | Phase 10 10-UAT.md | testing（10 个 pending scenarios，Phase 10 已 6/6 执行完、人工验收已通过）|

> 上述开放项均为过期跟踪产物，不阻塞 v1.1 交付：10-UAT 状态未翻牌（Phase 10 实际执行与人工验收均通过）；fix-conn02-envelope-boundary 是 v1.1 范围外的历史 quick_task。后续可在 v1.2 或日常维护中清理。
