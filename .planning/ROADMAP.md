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

## v1.1 — AI 智能回复集成（Shipped 2026-07-12）

详见 `.planning/milestones/v1.1-ROADMAP.md`。
**Milestone:** v1.1 · **Status:** ✅ SHIPPED

- [x] **Phase 7: Foundation** — 平台检测 + LLM Isolate 基础设施（INFRA-01/02/03/05）
- [x] **Phase 8: Model Management** — 双模型 ModelScope 下载 + ModelManager + ModelSetupPage + 全局 AI 开关（8/8 plans）
- [x] **Phase 9: AI Services** — DynamicContextSelector + SmartReplyService + OutputFilter + OOM 防护 + Tool Calling + 多模态地基（8/8 plans）
- [x] **Phase 10: Smart Reply UI** — SmartReplyBar 六状态 UI + 取消链六场景 + SettingsPage 集成 + KV Cache 复用（6/6 plans）
- [x] **Phase 11: Quality & Compliance** — 测试 + 审查 + AIGC 合规（4/4 plans）

---

## v1.2 — Aurora UI 重构（Shipped 2026-07-22 · Device Verification DEFERRED to v1.3 末尾）

详见 `.planning/milestones/v1.2-ROADMAP.md` / `v1.2-REQUIREMENTS.md` / `v1.2-RETROSPECTIVE.md`。
**Milestone:** v1.2 · **Status:** ✅ SHIPPED (code-level) + 12 项设备验证 DEFERRED

- [x] **Phase 12-21** — 完整 v1.2 路线图（详见 milestones/v1.2-ROADMAP.md / phases/v1.2-phases/ 归档）

---

## v1.3 — gRPC Health 重构（Active starting 2026-07-22）

**Milestone:** v1.3 · **Status:** 🚧 Planning
**Goal:** 提升 gRPC 连接层可靠性、可观测性、健壮性，落到 ConnectionHealthMonitor + GrpcEngine 拆分 + 重连策略加固，为生产环境稳定性兜底。同时收尾 v1.2 延后的 12 项设备验证。
**Branch:** `refactor/grpc-health`

### 阶段概览

| # | Phase | Goal | REQ-IDs | Success Criteria |
|---|-------|------|---------|------------------|
| 22 | **HEALTH-MON** ConnectionHealthMonitor 抽取 | 独立于 GrpcEngine 的主动探测 + 心跳调度模块，可观测连接状态 | GRPC-HEALTH-01 | 4 |
| 23 | **ENGINE-SPLIT** GrpcEngine 拆分 | GrpcConnection（连接管理）+ GrpcCaller（业务调用）双层 | GRPC-HEALTH-02 | 4 |
| 24 | **RECONNECT** 重连策略加固 | 指数退避 + 抖动 + 网络监听 + 退避预算 | GRPC-HEALTH-03 | 4 |
| 25 | **POOL-CANCEL** PendingPool 取消链路完整化 | CancelToken 取消 complete completer + CancelledException 透传 + withCancel helper（基于 fix/pending-pool-cancel-complete 分支 7 commits） | GRPC-HEALTH-04 | 4 |
| 26 | **HEARTBEAT** Heartbeat 服务化 | 独立 heartbeat stream + HeartbeatFailure 触发重连 | GRPC-HEALTH-05 | 3 |
| 27 | **OBSERVABILITY** 可观测性 | 连接事件流 + HealthStateNotifier + Metrics + logger | GRPC-HEALTH-06 | 3 |
| 28 | **DEVICE-CATCHUP** v1.2 设备验证收尾 | 12 项真机/模拟器统一跑（Phase 14/16/19/20/21）+ Phase 28 Wrap-up | DEVICE-DEFER-01..05 | 5 |

**Total**: 7 phases · 12 requirements · 100% coverage ✓

### Phase Details

#### Phase 22: ConnectionHealthMonitor 抽取 (HEALTH-MON)
**Goal:** 独立于 GrpcEngine 的主动探测 + 心跳调度模块，可观测连接状态
**Requirements:** GRPC-HEALTH-01
**Success Criteria:**
1. `ConnectionHealthMonitor` 模块创建，依赖 gRPC channel 但不依赖业务调用层
2. 提供 `Stream<ConnectionEvent>` 12 类型 (基础 5 + 扩展 7) — Plan 22-01 + 22-02 落地
3. 提供 `ConnectionHealth` 值对象 10 字段完整集 (基础 3 + 扩展 4 + 诊断 3) — Plan 22-01 落地
4. `connectionHealthMonitorProvider` Provider 暴露给 UI（loading 状态 / 断线提示 / 重连中提示）— 底层 Provider + ConnectionGuardService 高级门脸订阅 UI; D-09/D-10 双 Provider 保留
5. 单元测试覆盖 12 类 ConnectionEvent handleEvent + 5 Engine 状态映射 + Provider 生命周期 — Plan 22-02 已 23 测试全过
6. 集成测试覆盖 8 个 lifecycle 场景 + ProviderScope 注入链路 — Plan 22-04 已 10 测试全过
7. 10 ConnectionHealth 字段验证 + healthScore 8 边界条件 — Plan 22-04 已 18 测试全过
8. E2E 6 lifecycle 场景 (integration_test/) — Plan 22-04 已建文件 (E2E 需真机/模拟器跑)

**Status (2026-07-22):**
- Plan 22-01 ✅ ConnectionEvent / ConnectionHealth / Calculator (commits 1a118a5/2c9a57e/66e5b07/86dad6a)
- Plan 22-02 ✅ ConnectionHealthMonitor 核心类 + Provider (commits 7e271c5/a57b5b2/143abac)
- Plan 22-03 ✅ HeartbeatController 迁移 + ConnectionGuardService 订阅 (commits 0fcba2d/fcac851/7b90b4c/f85f2aa/ad6cf49)
- Plan 22-04 ✅ 集成测试 + 边界条件 + E2E lifecycle (commits 07b1344/6202db8/adbf470/5d4ef09/5015f01)

#### Phase 23: GrpcEngine 拆分 (ENGINE-SPLIT)
**Goal:** GrpcConnection（连接管理）+ GrpcCaller（请求分发）双层，关注点分离
**Requirements:** GRPC-HEALTH-02
**Success Criteria:**
1. **GrpcConnection**（连接层）：gRPC channel + Isolate spawn + 重连调度 + 心跳调度 + 连接状态广播 + token 回调注入
2. **GrpcCaller**（请求分发层）：method → Engine.send 路由 + PendingPool 请求-响应匹配 + Push 字节流分发（`_subscribers` Map + StreamController）+ sendBuffer 缓冲队列
3. **GrpcCaller 不接触 bytes**（Proto ↔ bytes 序列化仍归 GrpcCodec，不下沉到 GrpcCaller）
4. **GrpcCaller 不做 Proto ↔ Model 转换**（Domain Model 转换仍归 Repository，不下沉到 GrpcCaller）
5. 双层接口边界清晰，单元测试覆盖率 GrpcCaller ≥ 90% + GrpcConnection ≥ 90%
6. 现有 Repository 调用接口零改动（GrpcCodec 仍为 Repository 的唯一入口，向后兼容）
7. GrpcEngine 标记 `@Deprecated`（过渡期），由 GrpcConnection + GrpcCaller 组合替代

#### Phase 24: 重连策略加固 (RECONNECT)
**Goal:** 指数退避 + 抖动 + 网络监听 + 退避预算
**Requirements:** GRPC-HEALTH-03
**Success Criteria:**
1. 指数退避算法：`min(2^retry * 1s, 30s)`，base=1s, max=30s
2. 抖动 ±25% 避免雷鸣群效应
3. 网络监听（`connectivity_plus`）：离线时延长退避 ×5，恢复后立即尝试
4. 退避预算：max 10 retry/hour 滑动窗口，超出后停止重连 + 通知用户
5. 区分用户主动断开 vs 网络断开（用户主动断开 = 不重连）

#### Phase 25: PendingPool 取消链路完整化 (POOL-CANCEL)
**Goal:** CancelToken 取消时 complete completer + CancelledException 透传 + withCancel helper
**Requirements:** GRPC-HEALTH-04
**Depends on:** `fix/pending-pool-cancel-complete` 分支（7 commits 已存在，记忆 37974991）
**Success Criteria:**
1. `CancelToken` 取消时 `complete(completer, requestCancelled)`，Future 不挂起
2. `CancelScope` rebuild 不取消 token，仅 dispose 时取消
3. `CancelledException` 异常类型 + `ErrorMapper` 映射（requestCancelled=1012）
4. `withCancel` / `withCancelValue` helper 消除 80+ 行 cancel 样板代码
5. 所有 Notifier 走 `withCancel` 包装（grep `cancelToken.cancel()` 业务 Notifier 0 处）
6. 全量测试 ≥ 286 个全过（参考 fix 分支基线）

#### Phase 26: Heartbeat 服务化 (HEARTBEAT)
**Goal:** 独立 heartbeat stream（application layer ping/pong）
**Requirements:** GRPC-HEALTH-05
**Success Criteria:**
1. 独立 heartbeat stream（与 transport keepalive 区分：transport 30~45s Jitter / application 30~60s Jitter）
2. `HeartbeatFailure` 异常类型 + 触发 `GrpcConnection.reconnect()`
3. 心跳间隔可配置（默认 30s，弱网时 60s）
4. HeartbeatService 单元测试覆盖（success / timeout / reconnect-after-failure）

#### Phase 27: 可观测性 (OBSERVABILITY)
**Goal:** 连接事件流 → UI 集成 + HealthStateNotifier + Metrics + logger
**Requirements:** GRPC-HEALTH-06
**Success Criteria:**
1. 连接事件流 → UI（loading bar / 断线 banner / 重连中 toast）
2. `ConnectionHealth` 暴露给 DevTools / debug overlay
3. Metrics（重连次数 / 心跳延迟 / 退避命中 / PendingPool size）— debug 级别 MetricsNotifier
4. logger 接入（debug 级别日志，info 级别 Metrics）
5. flutter analyze 0 issues + 全量测试全过

#### Phase 28: v1.2 设备验证收尾 + Wrap-up (DEVICE-CATCHUP)
**Goal:** 12 项真机/模拟器统一跑 + Phase 22-27 集成测试 + v1.3 归档
**Requirements:** DEVICE-DEFER-01..05
**Success Criteria:**
1. Phase 14 Cl1-Cl5（5 项）真机/模拟器全过
2. Phase 16 dialog 协作 + 嵌套 + light barrierColor（3 项）真机/模拟器全过
3. Phase 19 19-#4 iOS Cupertino 过渡（1 项）iOS Simulator 验证
4. Phase 20 F1 main 抽离后冷启动 + F2 视觉一致性核验（2 项）
5. Phase 21 G1 AI 助手页视觉对比（1 项）
6. Phase 22-27 集成测试（E2E：登录 → 断网 → 重连 → 恢复）
7. v1.3 归档（v1.3-ROADMAP.md / v1.3-REQUIREMENTS.md / v1.3-RETROSPECTIVE.md + git tag v1.4）

### 风险与挑战

#### 技术风险
1. **GrpcEngine 拆分可能影响所有调用方**：Repository 层全部走 GrpcCodec 间接调用 GrpcEngine，拆分后接口稳定性是关键
2. **重连策略加固要避免过度重连**：退避预算必须严格控制，否则被服务端封禁
3. **Heartbeat 与 transport keepalive 的边界**：两者职责需明确，避免双重心跳开销
4. **PendingPool 取消链路改动可能影响 Notifier 大量调用方**：所有 Notifier 走 withCancel 包装，cancelToken getter 直接使用，迁移工作量大

#### 业务风险
1. **设备验证项 12 项**：统一跑需准备 iOS Simulator + Android 真机 + macOS 触控板测试环境
2. **Heartbeat 频率与现有 keepalive 是否冲突**：需评估 Phase 26

### 决策待办

- [ ] Phase 拆分细节（域研究后细化）
- [ ] ConnectionHealthMonitor 接口签名（Stream<ConnectionEvent> vs Riverpod Notifier）
- [ ] GrpcConnection/GrpcCaller 双层粒度（接口边界 + 单元测试覆盖）
- [ ] 重连策略参数（指数退避 base/max/抖动范围 + 退避预算窗口）
- [ ] Heartbeat 频率（与现有 keepalive 是否冲突）
- [ ] 设备验证批次与门槛（哪些必须 PASS 才算 v1.3 完工）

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
| 7-11 Foundation → Quality | 30/30 | ✅ Shipped | v1.1 |
| 12-21 Aurora UI 重构 | ~30/30 + 13 A-option commits | ✅ Shipped | v1.2 |
| 22. ConnectionHealthMonitor 抽取 | TBD | ⬜ Not Started | v1.3 |
| 23. GrpcEngine 拆分 | TBD | ⬜ Not Started | v1.3 |
| 24. 重连策略加固 | TBD | ⬜ Not Started | v1.3 |
| 25. PendingPool 取消链路完整化 | TBD | ⬜ Not Started | v1.3 |
| 26. Heartbeat 服务化 | TBD | ⬜ Not Started | v1.3 |
| 27. 可观测性 | TBD | ⬜ Not Started | v1.3 |
| 28. v1.2 设备验证收尾 + Wrap-up | TBD | ⬜ Not Started | v1.3 |