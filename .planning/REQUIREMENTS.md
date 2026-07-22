# Requirements: Nebula Chat — v1.3 gRPC Health 重构

**Defined:** 2026-07-22
**Milestone:** v1.3
**Core Value:** 提升 gRPC 连接层可靠性、可观测性、健壮性，落到 ConnectionHealthMonitor + GrpcEngine 拆分 + 重连策略加固，为生产环境稳定性兜底。同时收尾 v1.2 延后的 12 项设备验证。

## v1.3 Requirements

### gRPC 健康监控（GRPC-HEALTH — 主线）

- [x] **GRPC-HEALTH-01**: User can observe connection health via `ConnectionHealthMonitor`
  - 模块独立于 `GrpcEngine`，主动探测 + 心跳调度
  - 提供 `Stream<ConnectionEvent>` (connecting / connected / reconnecting / disconnected / failed)
  - 提供 `ConnectionHealth` 值对象 (latency / lastHeartbeat / reconnectCount / uptime)
  - `ConnectionStateNotifier` Provider 暴露给 UI（loading 状态 / 断线提示 / 重连中提示）

- [ ] **GRPC-HEALTH-02**: `GrpcEngine` 拆分为 `GrpcConnection` + `GrpcCaller` 双层（关注点分离）
  - **GrpcConnection**（连接层）：gRPC channel 管理 + Isolate spawn 生命周期 + 重连调度 + 心跳调度 + 连接状态广播（3 个 StreamController）+ token 回调注入
  - **GrpcCaller**（请求分发层）：method → Engine.send 路由 + PendingPool 请求-响应匹配 + Push 字节流分发（`_subscribers` Map + StreamController）+ sendBuffer 缓冲队列
  - **职责边界红线**：GrpcCaller 不接触 bytes（Proto ↔ bytes 序列化仍归 GrpcCodec），GrpcCaller 不做 Proto ↔ Model 转换（Domain Model 转换仍归 Repository）
  - 双层接口边界清晰 + 独立单元测试覆盖（GrpcCaller ≥ 90% + GrpcConnection ≥ 90%）
  - 不破坏现有 Repository 调用接口（GrpcCodec 仍为 Repository 的唯一入口，向后兼容）
  - GrpcEngine 标记 `@Deprecated`（过渡期），由 GrpcConnection + GrpcCaller 组合替代

- [ ] **GRPC-HEALTH-03**: 重连策略加固
  - 指数退避：`min(2^retry * baseMs, maxMs)`，base=1s, max=30s
  - 抖动（jitter）：避免雷鸣群效应（random ±25%）
  - 网络监听（`connectivity_plus`）：离线时延长退避间隔（×5），恢复后立即尝试
  - 退避预算：max 10 retry/hour 滑动窗口，超出后停止重连 + 通知用户
  - 区分用户主动断开 vs 网络断开（用户主动断开 = 不重连）

- [ ] **GRPC-HEALTH-04**: PendingPool 取消链路完整化（基于 fix/pending-pool-cancel-complete 分支 7 commits）
  - `CancelToken` 取消时 `complete(completer, requestCancelled)`，Future 不挂起
  - `CancelScope` rebuild 不取消 token，仅 dispose 时取消
  - `CancelledException` 异常类型 + `ErrorMapper` 映射（requestCancelled=1012）
  - `withCancel` / `withCancelValue` helper 消除 80+ 行 cancel 样板代码
  - 所有 Notifier 走 `withCancel` 包装（grep `cancelToken.cancel()` 业务 Notifier 0 处）

- [ ] **GRPC-HEALTH-05**: Heartbeat 服务化
  - 独立 heartbeat stream（application layer ping/pong）
  - 与 transport keepalive 区分（transport: 30~45s Jitter / application: 30~60s Jitter）
  - `HeartbeatFailure` 触发 `GrpcConnection.reconnect()`
  - 心跳间隔可配置（默认 30s，弱网时 60s）

- [ ] **GRPC-HEALTH-06**: 可观测性
  - 连接事件流 → UI 集成（loading bar / 断线 banner / 重连中 toast）
  - `ConnectionHealth` 暴露给 DevTools / debug overlay
  - Metrics（重连次数 / 心跳延迟 / 退避命中 / PendingPool size）
  - logger 接入（debug 级别日志，info 级别 Metrics）

### v1.2 设备验证收尾（DEVICE-DEFER — 收尾）

- [ ] **DEVICE-DEFER-01**: Phase 14 设备验证（5 项）
  - Cl1: 软分组容器 + Slidable 完整裁切（5 调用方）
  - Cl2: 分组间距/变淡（多组场景）
  - Cl3: 群成员裸 tile 长按菜单（群信息页）
  - Cl4: 长列表滚动流畅度（100+ 条数据）
  - Cl5: Light 主题无崩溃（所有 page + dialog + sheet）

- [ ] **DEVICE-DEFER-02**: Phase 16 设备验证（3 项）
  - dialog dismiss 与 `LoadingBarrier` 协作
  - 多模态 dialog 嵌套与 sheet 滚动
  - Light 主题下 `barrierColor` 正确性

- [ ] **DEVICE-DEFER-03**: Phase 19 设备验证（1 项）
  - 19-#4 iOS Cupertino 过渡

- [ ] **DEVICE-DEFER-04**: Phase 20 设备验证（2 项）
  - F1 main.dart 抽离后冷启动 splash → 路由 → chat/login 完整流程
  - F2 视觉一致性核验（golden pass 等同真机视觉）

- [ ] **DEVICE-DEFER-05**: Phase 21 设备验证（1 项）
  - G1 AI 助手页视觉对比（暗色主场 + 终端提示符 + WelcomeView auroraGradient）

---

## Future Requirements (Deferred to v1.4+)

| Requirement | Reason |
|-------------|--------|
| 自适应码流 / WebTransport | gRPC 之外传输层选项，v1.4+ 评估 |
| 多 gRPC 连接池（按业务分片） | 当前单一连接够用，扩展时考虑 |
| 服务端流订阅（SSE-style） | 大消息推送考虑，本期不需要 |
| AI 智能回复 2.0（多模态 + RAG） | v1.1 基础已铺，v1.4+ 增量 |
| 端到端加密 | 安全重大决策，v2.0+ 考虑 |
| WebRTC / 音视频 | v2.0+ 业务决策 |

## Out of Scope

Explicitly excluded from v1.3. Documented to prevent scope creep.

| Feature | Reason |
|---------|--------|
| 全量重写 gRPC 协议层 | Proto 协议稳定，只动连接管理层 |
| 替换 grpc 包（grpc-dart / grpc-web） | v1.0 已选 grpc ^4.0，升级到 v5 已纳入 v1.4+ |
| 全链路 APM（OpenTelemetry） | 接入成本大，v1.3 仅基础 Metrics |
| 服务端推送压缩优化 | 服务端决策，客户端无能为力 |
| 自定义 DNS resolver | v1.3 仅复用 grpc 内置 |

## Traceability

Mapped to phases (per `.planning/ROADMAP.md`).

| Requirement | Phase | Status |
|-------------|-------|--------|
| GRPC-HEALTH-01 | Phase 22 — ConnectionHealthMonitor 抽取 | ✅ Complete (Plan 22-01 + 22-02 + 22-03 + 22-04) |
| GRPC-HEALTH-02 | Phase 23 — GrpcEngine 拆分 | ⬜ Not Started |
| GRPC-HEALTH-03 | Phase 24 — 重连策略加固 | ⬜ Not Started |
| GRPC-HEALTH-04 | Phase 25 — PendingPool 取消链路完整化 | ⬜ Not Started |
| GRPC-HEALTH-05 | Phase 26 — Heartbeat 服务化 | ⬜ Not Started |
| GRPC-HEALTH-06 | Phase 27 — 可观测性 | ⬜ Not Started |
| DEVICE-DEFER-01..05 | Phase 28 — v1.2 设备验证收尾 + Wrap-up | ⬜ Not Started |

**Coverage:**
- 12 requirements · 7 phases · 100% coverage ✓

**Coverage:**
- v1.3 requirements: 7 + 5 = 12 total (7 grpc + 5 device-defer)
- Out of Scope: 6 explicit exclusions
- Future: 6 deferred to v1.4+

---

*Requirements defined: 2026-07-22 for milestone v1.3 gRPC Health 重构*
*Derived from: `.planning/seeds/seed-v1.3-grpc-health.md` (A+B+C+D+E+F+G scope, based on user 拍板) + 记忆 37974991 (PendingPool 最终方案) + 记忆 85795067 (设备验证延迟规则) + 记忆 38475129 (gitignore 约定)*