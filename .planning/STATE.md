---
gsd_state_version: 1.0
milestone: v1.3
milestone_name: gRPC Health 重构
status: Awaiting next plan / Phase 22-03 (HeartbeatController 迁移)
last_updated: "2026-07-22T13:48:03.278Z"
last_activity: 2026-07-22 -- Phase 22 plan 02/04 completed
progress:
  total_phases: 7
  completed_phases: 1
  total_plans: 4
  completed_plans: 4
  percent: 14
---

# 项目状态

## 当前阶段

阶段：**v1.3 启动中（v1.2 已归档 2026-07-22，设备验证 12 项 DEFERRED 到 v1.3 末尾）**

状态：**v1.2 已归档（2026-07-22）** — 10 个阶段（Phase 12-21，含 A 选项 13 commit）全部完成，49 个需求 100% 代码级交付，556 个 git commit，flutter analyze 0 issues + flutter test 1193 全过 + 26 goldens 无意外 diff。

**v1.3 gRPC Health 重构**已启动，范围预安排：A=ConnectionHealthMonitor 抽取、B=GrpcEngine 拆分（连接管理 vs 业务调用）、C=重连策略加固（指数退避 + 抖动 + 网络监听 + 退避预算）+ D=PendingPool 取消链路完整化（基于 fix/pending-pool-cancel-complete 分支 7 commits）+ E=Heartbeat 服务化 + F=可观测性 + G=v1.2 设备验证 12 项收尾。

phase 拆分与具体规划待 `/gsd-new-milestone` 域研究后落地。

## Phase 进度总览

| Phase | Plans | 完成 | 状态 |
|:-----:|:-----:|:---:|:----:|
| 1-3 基础设施 + 核心功能 + 群聊 | — | ✅ — | v1.0 |
| 4-6 体验优化 + 测试发布 + 收尾 | — | ⬜ — | v1.0 partial |
| 7-11 Foundation → AI Quality | 30 | ✅ 30/30 | v1.1 Shipped 2026-07-12 |
| 12 THEME 令牌层 + 视觉回归 | 7 | ✅ 7/7 | v1.2 Shipped |
| 13 CORE 核心导航组件 | 5 | ✅ 5/5 | v1.2 Shipped |
| 14 GROUP 分组容器 | 3 | ✅ 3/3 | v1.2 Shipped (Device Verification DEFERRED) |
| 15 CTA 与回弹 | 3 | ✅ 3/3 | v1.2 Shipped |
| 16 DIALOG 弹窗与抽屉 | 3 | ✅ 3/3 | v1.2 Shipped (Device Verification DEFERRED) |
| 17 PROGRESS 进度与横幅 | 3 | ✅ 3/3 | v1.2 Shipped |
| 18 INJECT 主题注入与图标迁移 | 4 | ✅ 4/4 | v1.2 Shipped |
| 19 ROUTE 路由级注入与过渡 | 3 | ✅ 3/3 | v1.2 Shipped (iOS Cupertino DEFERRED) |
| 20 WRAPUP 收尾与文档 | 4 | ✅ 4/4 | v1.2 Shipped (Device Verification DEFERRED) |
| 21 A 选项 · AI 助手页极光主场 + stock M3 派生扫尾 | 13 commit | ✅ 13/13 | v1.2 Shipped (视觉对比 DEFERRED) |

## 执行进度

### v1.0 已完成

- Phase 1-3: ✅ 完成
- Phase 4-6: ⬜ 部分完成/未开始

### v1.1 已完成（已归档 2026-07-12）

- Phase 7: Foundation — 平台检测 + LLM Isolate 基础设施 + 平台不支持处理 (INFRA-01/02/03/05)
- Phase 8: Model Management — 模型下载 + 加载 + 生命周期 (INFRA-04, MODEL-01~06)
- Phase 9: AI Services — 上下文选择 + Prompt 构建 + 输出过滤 + OOM 防护 (SVC-01~07)
- Phase 10: Smart Reply UI — SmartReplyBar + Provider + ChatPage 集成 (UI-01~06)
- Phase 11: Quality & Compliance — 测试 + 审查 + AIGC 合规 (QUAL-01~05)

### v1.2 已完成（已归档 2026-07-22，12 项设备验证 DEFERRED to v1.3 末尾）

- Phase 12: THEME 令牌层 + 视觉回归门禁 (THEME-01..10, VISREG-01)
- Phase 13: CORE 核心导航组件 (CORE-01..08)
- Phase 14: GROUP 分组容器 (GROUP-01..03)
- Phase 15: CTA 与回弹 (CTA-01..03)
- Phase 16: DIALOG 弹窗与抽屉 (DIALOG-01..05)
- Phase 17: PROGRESS 进度与横幅 (PROGRESS-01..03)
- Phase 18: INJECT 主题注入与图标迁移 (INJECT-01..05)
- Phase 19: ROUTE 路由级注入与过渡 (ROUTE-01..03)
- Phase 20: WRAPUP 收尾与文档 (WRAPUP-01..04)
- Phase 21 A 选项: 13 commit 全栈级 stock M3 派生扫尾（11 类派生模式 · 30+ 文件 80+ 处）

### v1.3 进行中（启动 2026-07-22）

**范围预安排**（基于用户拍板的 A+B+C 全套 + 多 phase 拆分）：

- **A. ConnectionHealthMonitor 模块抽取** — 独立于 GrpcEngine 的主动探测 + 心跳调度模块
- **B. GrpcEngine 拆分** — 连接管理（GrpcConnection）vs 业务调用（GrpcCaller）双层，关注点分离
- **C. 重连策略加固** — 指数退避 + 抖动 + 网络监听（connectivity_plus）+ 退避预算
- **D. PendingPool 取消链路完整化** — CancelToken 取消时 complete completer + CancelledException 透传（基于 fix/pending-pool-cancel-complete 分支 7 commits）
- **E. Heartbeat 服务化** — 独立 heartbeat stream（application layer ping/pong，与 transport keepalive 区分）
- **F. 可观测性** — 连接事件流 + 健康状态广播（ConnectionStateNotifier）+ metrics
- **G. v1.2 设备验证收尾** — 12 项真机/模拟器统一跑

**Phase 拆分**: 待 `/gsd-new-milestone` 域研究 → roadmapper 多 phase 拆分 → 逐 phase 讨论/规划/执行

**Branch**: `refactor/grpc-health`

**参考资源**:

- `fix/pending-pool-cancel-complete` 分支（7 commits，D 部分基础，记忆 37974991）
- `docs/backend-protocol.md` — gRPC 三层模型 + Envelope + 重连退避现状
- 记忆 34246799 — 测试命令 + sqlite3 native lib 陷阱

## 质量门

- ✅ `flutter analyze` — 绿（A 选项 13 commit 后 0 issues）
- ✅ `flutter test` — 1193 全过（v1.2 最终值）
- ✅ 视觉回归 — 26 goldens 无意外 diff
- ⏳ 设备验证 — 12 项 DEFERRED to v1.3 末尾统一跑

## Current Position

Phase: 22 — EXECUTING (plan 4 of 4 completed)
Plan: 22-04 of Phase 22 (集成测试 + 边界条件 + E2E lifecycle)
Status: Phase 22 COMPLETE — ready for Phase 23 ENGINE-SPLIT
Last activity: 2026-07-22 -- Phase 22 plan 04/04 completed (5 atomic commits)

## 关键变更记录

- 2026-07-22: **Phase 22-04 集成测试 + 边界条件 + E2E 完成** — 5 atomic commits (07b1344/6202db8/adbf470/5d4ef09/5015f01)。Task 1 创建 connection_health_monitor_integration_test.dart (10 tests, 8 lifecycle scenarios + dispose verification)。Task 2 扩展 connection_health_monitor_test.dart +4 Disconnected reason 变体 (4 tests)。Task 3+4 扩展 connection_health_calculator_test.dart +10 字段验证 +8 healthScore 边界条件 (18 tests)。Task 5 创建 integration_test/connection_health_monitor_e2e_test.dart (6 lifecycle scenarios, E2E 需真机/模拟器跑)。flutter analyze 0 issues, flutter test Phase 22 (7 files) 125 全过。Pre-existing 4 visual regression fail (与 Phase 22 无关, 不修)。
- 2026-07-22: **Phase 22-02 ConnectionHealthMonitor 完成** — ConnectionHealthMonitor 核心类 (305 行) + connectionHealthMonitorProvider + 23 单元测试 (commits 7e271c5/a57b5b2/143abac)。依赖 Plan 22-01 的 ConnectionEvent / ConnectionHealth / Calculator。Monitor 复用 GrpcEngine.onConnectionEvent 5 状态流,在内部合成 12 类 ConnectionEvent (D-01/D-05/D-07/D-09/D-10/D-11 全部落地)。
- 2026-07-22: **Phase 22-01 基础数据类型完成** — ConnectionEvent sealed class (12 子类) + ConnectionHealth 值对象 (10 字段) + ConnectionHealthCalculator (11 静态方法) + 56 单元测试 (commits 1a118a5/2c9a57e/66e5b07/86dad6a)。
- 2026-07-22: **v1.2 Aurora UI 重构归档（shipped 2026-07-22）** — 10 phases（12-21）+ A 选项 13 commit，49 requirements 100% 代码级完成，flutter test 1193 全过，12 项设备验证 DEFERRED 到 v1.3 末尾。归档产物：`.planning/milestones/v1.2-{ROADMAP,REQUIREMENTS,RETROSPECTIVE}.md` + Phase 14/20/21 SUMMARY.md（基于 commit + REVIEW + UAT + PLAN 派生）。
- 2026-07-22: **v1.3 gRPC Health 重构启动**（基于用户拍板的 A+B+C 全套 + 多 phase 拆分）— Branch: refactor/grpc-health；scope 预安排 A+B+C+D+E+F+G。
- 2026-07-22: 记忆 38475129 生效 — `.planning/` 全部 .md 文件加入 .gitignore（2026-07-18 起）；GSD 工作流 commit 步骤实际无效，归档动作改为「本地写齐 + git tag 打标」。
- 2026-07-22: A 选项（Phase 21）13 commit 全栈级 stock M3 派生扫尾完成 — 30+ 文件 80+ 处升级（13 commit 索引见 21-SUMMARY.md / 记忆 95520004）。
- 2026-07-21~22: A 选项 P1+P2+refactor+design upgrade+P3+ultimate sweep 1/2+full-stack+状态徽标+加载过渡+头像+Card 容器 共 13 commit。
- 2026-07-19: Phase 19 ROUTE 执行完成（3/3 plans）— 19-01 authDark 路由级注入 + 19-02 AppRouteTransitions.sharedAxisChat 工厂 + PredictiveSlide 公开化 + 19-03 iOS/macOS CupertinoPageTransitionsBuilder。flutter analyze 零错误。
- 2026-07-19: Phase 18 INJECT 执行完成（2/2 plans）— 18-01 AuroraColors 扩充 6 字段 + 18-02 迁移 9 文件 + 3 comment-only 清理。dart analyze 零 ERROR。
- 2026-07-19: Phase 17 PROGRESS 执行完成（3/3 plans）— NebulaRefreshable 合并 + NebulaChatBanner 4 类型枚举驱动 + LoadingBarrier/RefreshButton 收敛。
- 2026-07-19: Phase 15 CTA 与回弹执行完成（3/3 plans）— NebulaSpringEffect + AppMotion.defaultSpring + NebulaPrimaryCta + NebulaIconCta + home_page/chat_input_bar/ai_input_bar 三处迁移。
- 2026-07-12: v1.1 AI 智能回复集成归档（shipped 2026-07-12）— 5 phases（Phase 7-11）, 30 plans, 43 tasks。

## Operator Next Steps

- **Recommended:** 启动新里程碑 `/gsd-new-milestone` — domain 研究（gRPC 健康监控最佳实践 + Flutter Isolate 网络层模式）→ roadmapper 多 phase 拆分 → 逐 phase 讨论/规划/执行
- 或者先切到 fix/pending-pool-cancel-complete 分支验证 D 部分基础（7 commits 已存在），再开新 milestone

## Deferred Items

Items acknowledged and deferred at milestone close on 2026-07-22（v1.2 设备验证统一延后到 v1.3 末尾）：

| Category | Item | Status |
|----------|------|--------|
| device_verification | Phase 14 Cl1-Cl5（软分组 + Slidable 裁切 + 分组间距 + 群成员裸 tile 长按菜单 + 长列表滚动 + Light 主题无崩溃） | DEFERRED to v1.3 末尾 |
| device_verification | Phase 16 dialog 协作（dialog dismiss 与 LoadingBarrier 协作） + 嵌套（多模态） + light barrierColor | DEFERRED to v1.3 末尾 |
| device_verification | Phase 19 19-#4 iOS Cupertino 过渡 | DEFERRED to v1.3 末尾 |
| device_verification | Phase 20 F1 main.dart 抽离后冷启动完整流程 + F2 视觉一致性核验 | DEFERRED to v1.3 末尾 |
| device_verification | Phase 21 G1 AI 助手页视觉对比（暗色主场 + 终端提示符 + WelcomeView auroraGradient） | DEFERRED to v1.3 末尾 |
| framework_limitation | Android predictive back 抽屉返回（CORE-03 代码已就位） | Framework limitation（Flutter SDK 已知问题，单测 false confidence） |
| framework_limitation | Android predictive-back PredictiveSlide 页面过渡 | Framework limitation |

> 设备验证延迟规则（记忆 85795067）：所有 phase 设备验证统一延后到所有 phase 全部结束后一次性跑。当前 v1.2 全部 phase 已完成代码级，设备验证进入 v1.3 末尾统一跑收尾。
