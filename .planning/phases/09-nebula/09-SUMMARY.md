---
phase: 09-nebula
plan: 01-02
subsystem: external-query
tags: [external-query, nebula-forward, web-search, weather, call-service, riverpod, middleware, skill]

# Dependency graph
requires:
  - phase: 07-nebula
    provides: AssistantPage / AIAssistantNotifier / AssistantService（人格化聊天 + legacy 标记工具）
  - phase: 08-nebula
    provides: CloudProvider / CloudProviderRegistry 模式（Provider 抽象 + 幂等注册）
  - phase: 05-nebula
    provides: AgentTracer / SkillTracer（observability 可观测性）
provides:
  - ExternalQueryProvider 抽象 + ExternalQueryMode + ExternalQueryResult + TestResult
  - NebulaExternalQueryProvider（唯一默认，走统一 call_service）
  - ExternalServiceGateway / ExternalQueryRepository 迁移（legacy 容错 + strict callService/listServices）
  - ExternalQueryProviderRegistry + ExternalQueryRouter（默认仅 nebula）
  - ExternalQueryMiddleware（缓存 + 限流 + 超时 + 取消）
  - WebSearchSkill + WeatherSkill（走 call_service，formatted 注入 LLM context）
  - AgentHub 条件注册 + _defaultIntentMap 路由条目
affects: [phase 10-nebula (LLM Function Calling)]

# Tech tracking
tech-stack:
  added: []
  patterns:
    - "ExternalQueryProvider 抽象 + 唯一默认 Provider（镜像 CloudProvider 三段式）"
    - "Registry 幂等注册（_registered flag + any 防重，镜像 CloudProviderRegistry）"
    - "Middleware 缓存 key = 'serviceId:jsonEncode(params)'（含 serviceId+params）"
    - "Skill 构造注入 Provider（非 SkillContext.resources，Pitfall 5）"
    - "result_json 用 dart:convert jsonDecode（非 SchemaParser，Pitfall 3）"

key-files:
  created:
    - lib/core/services/llm/external/external_query_provider.dart
    - lib/core/services/llm/external/external_query_repository.dart
    - lib/core/services/llm/external/nebula_external_query_provider.dart
    - lib/core/services/llm/external/external_query_registry.dart
    - lib/core/services/llm/external/external_query_router.dart
    - lib/core/services/llm/external/external_query_middleware.dart
    - lib/core/services/llm/external/external_query_providers.dart
    - lib/features/ai/skill/web_search_skill.dart
    - lib/features/ai/skill/weather_skill.dart
  modified:
    - lib/core/services/llm/agent/agent_hub.dart
    - lib/core/services/llm/agent/routing_strategy.dart
    - lib/features/ai_assistant/data/services/assistant_service.dart
    - lib/features/ai_assistant/providers/ai_assistant_notifier.dart

key-decisions:
  - "类名改用 ExternalQueryRepository（RESEARCH A5：功能与既有一致，类名清晰）"
  - "ExternalQueryProvider.category 用 'external'（Claude discretion，A4）"
  - "Middleware 默认常量：缓存 TTL 5min / 限流 60/min / 超时 15s"
  - "healthCheck 经 repo.listServices(ids: ['web_search','weather']) 探测（当前无 UI 消费）"
  - "Middleware 取消用 skill_context_deps.CancellationToken（有 throwIfCanceled，对齐 SkillContext 契约）"

patterns-established:
  - "外部查询统一走 call_service，不经 direct external/web_search（D-04）"
  - "迁移不重写：legacy queryWeather/webSearch 容错保留（D-02），strict callService/listServices 异常上抛"
  - "result_json 按 serviceId 分支容忍 items 缺失（web_search 有 items，weather 无）"
  - "AgentHub 条件注册镜像 messages != null 模式（externalQuery != null 时注册 WebSearch/Weather）"

requirements-completed: [EXTERNAL-01, EXTERNAL-02, EXTERNAL-03, EXTERNAL-04, EXTERNAL-05, EXTERNAL-06, EXTERNAL-07]

# Metrics
duration: 68min
completed: 2026-08-02
---

# Phase 9: 外部查询（Nebula 转发）Summary

**外部查询统一经 Nebula 后端转发（客户端零 API Key），WebSearchSkill/WeatherSkill 走 call_service 解析服务端权威 formatted + 结构化 items，中间件提供缓存/限流/超时/取消保护**

## Performance

- **Duration:** 68 min
- **Started:** 2026-08-02T01:31:09Z
- **Completed:** 2026-08-02T02:39:09Z
- **Tasks:** 7 (1.1-1.5 + 2.1-2.2)
- **Files modified:** 27

## Accomplishments
- ExternalQueryProvider 抽象 + ExternalQueryMode（nebula/customDirect）+ ExternalQueryResult（formatted + items）+ TestResult
- NebulaExternalQueryProvider 唯一默认 Provider，走统一 `call_service` 解析 result_json
- ExternalServiceRepository 迁移至 `core/services/llm/external/`（legacy 容错保留 + strict callService/listServices），原文件删除无 shim
- ExternalQueryProviderRegistry（幂等注册，默认仅 nebula）+ ExternalQueryRouter（按 serviceId/category 路由）
- ExternalQueryMiddleware（缓存 TTL 5min + 限流 60/min + 超时 15s + 取消），复用既有异常原语
- WebSearchSkill + WeatherSkill 走统一 call_service（formatted 注入 LLM context，异常 → SkillFailure）
- AgentHub 条件注册 WebSearchSkill/WeatherSkill + _defaultIntentMap 加 web_search/weather 条目
- 3 lib + 5 test import 收敛，`flutter analyze` 0 error，327 测试全绿

## Task Commits

1. **Task 1.1: ExternalQueryProvider 抽象** - `65c570f` (test) + `04503bd` (feat)
2. **Task 1.2: NebulaExternalQueryProvider** - `effc322` (test) + `4283095` (feat)
3. **Task 1.3: Repository 迁移 + import 收敛** - `a67b44e` (test) + `7e23a1c` (feat)
4. **Task 1.4: Registry + Router** - `1431607` (feat, 含 test)
5. **Task 1.5: Middleware** - `6120bb9` (feat, 含 test)
6. **Task 2.1: WebSearchSkill + WeatherSkill** - `f04a000` (feat, 含 test)
7. **Task 2.2: Agent 路由注册** - `5d06ce3` (feat, 含 test)

## Files Created/Modified

**Created (lib):**
- `lib/core/services/llm/external/external_query_provider.dart` - ExternalQueryProvider 抽象 + ExternalQueryMode + ExternalQueryResult + TestResult
- `lib/core/services/llm/external/external_query_repository.dart` - 迁移后的 ExternalQueryRepository（legacy 容错 + strict）
- `lib/core/services/llm/external/nebula_external_query_provider.dart` - 唯一默认 Provider（走 call_service）
- `lib/core/services/llm/external/external_query_registry.dart` - Provider 注册表（默认仅 nebula）
- `lib/core/services/llm/external/external_query_router.dart` - 按 serviceId/category 路由
- `lib/core/services/llm/external/external_query_middleware.dart` - 缓存+限流+超时+取消
- `lib/core/services/llm/external/external_query_providers.dart` - Riverpod 接线
- `lib/features/ai/skill/web_search_skill.dart` - WebSearchSkill（formatted + items）
- `lib/features/ai/skill/weather_skill.dart` - WeatherSkill（仅 formatted）

**Created (test):**
- `test/core/services/llm/external/external_query_provider_test.dart` - 7 tests
- `test/core/services/llm/external/external_query_repository_test.dart` - 11 tests
- `test/core/services/llm/external/nebula_external_query_provider_test.dart` - 6 tests
- `test/core/services/llm/external/external_query_registry_test.dart` - 7 tests
- `test/core/services/llm/external/external_query_middleware_test.dart` - 8 tests
- `test/features/ai/skill/web_search_skill_test.dart` - 5 tests
- `test/features/ai/skill/weather_skill_test.dart` - 3 tests

**Modified (lib):**
- `lib/core/services/llm/agent/agent_hub.dart` - 新增 externalQuery 条件注册
- `lib/core/services/llm/agent/routing_strategy.dart` - _defaultIntentMap 加 web_search/weather
- `lib/features/ai_assistant/data/services/assistant_service.dart` - import 收敛
- `lib/features/ai_assistant/providers/ai_assistant_notifier.dart` - import 收敛

**Modified (test):**
- `test/core/services/llm/agent/agent_hub_test.dart` - 新增 Phase 9 注册测试
- `test/features/ai_assistant/data/services/assistant_service_test.dart` - import 收敛
- `test/features/ai_assistant/providers/ai_assistant_approval_tracer_test.dart` - import 收敛
- `test/features/ai_assistant/providers/ai_assistant_u1_test.dart` - import 收敛
- `test/features/ai_assistant/providers/ai_assistant_notifier_test.dart` - import 收敛
- `test/features/ai_assistant/skill/assistant_chat_skill_test.dart` - import 收敛

**Deleted:**
- `lib/features/ai_assistant/data/services/external_service_repository.dart` - 迁移删除（不建 shim）

## Decisions Made
- **类名改用 ExternalQueryRepository**：迁移时保留功能与既有一致（D-01），类名更清晰表达 strict 路径
- **ExternalQueryProvider.category = 'external'**：Claude discretion（A4），当前无 UI 消费
- **Middleware 默认常量**：缓存 TTL 5min / 限流 60/min/服务 / 超时 15s（A1 + 旧 PLAN 建议）
- **healthCheck 经 repo.listServices 探测**：构造注入 ids: ['web_search','weather']，当前无 UI 消费（A4）
- **Middleware 取消类型**：用 `skill_context_deps.CancellationToken`（有 throwIfCanceled()），而非 `grpc_codec.CancelToken`（无此方法），因 Skill 经 SkillContext.cancel 传递取消

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 3 - Blocking] Task 1.2 依赖 Task 1.3 的 ExternalQueryRepository 类型**
- **Found during:** Task 1.2 (NebulaExternalQueryProvider 构造注入)
- **Issue:** NebulaExternalQueryProvider 需要 `ExternalQueryRepository` 类型用于构造注入，但该类型在 Task 1.3（Repository 迁移）才创建
- **Fix:** 调整执行顺序——先创建 `external_query_repository.dart`（迁移核心交付物），再实现 `NebulaExternalQueryProvider`。Repository 与 Provider 在 Task 1.2/1.3 联合提交
- **Files modified:** external_query_repository.dart, nebula_external_query_provider.dart
- **Verification:** 所有 327 测试通过
- **Committed in:** `4283095`

**2. [Rule 1 - Bug] WebSearchSkill/WeatherSkill 测试 Fake 抛 StateError 未被捕获**
- **Found during:** Task 2.1 (异常→SkillFailure 测试)
- **Issue:** 测试 Fake 抛 `StateError`（Error 类型），而 Skill 实现用 `on Exception catch`（只捕获 Exception），测试失败
- **Fix:** 将 Fake 改为抛 `Exception('provider error')`，匹配 Skill 的异常降级路径
- **Files modified:** web_search_skill_test.dart, weather_skill_test.dart
- **Verification:** 两 Skill 测试全过
- **Committed in:** `f04a000`

**3. [Rule 1 - Bug] Task 1.3 的 providers 文件引用尚未创建的类**
- **Found during:** Task 1.3 (external_query_providers.dart)
- **Issue:** 初始版本的 providers 文件引用了 `ExternalQueryMiddleware`/`ExternalQueryProviderRegistry`/`ExternalQueryRouter`，这些类在 Task 1.4/1.5 才创建，导致编译失败
- **Fix:** 先创建最小 providers 文件（仅 repository + provider），待 Task 1.4/1.5 完成后补全全部 providers
- **Files modified:** external_query_providers.dart
- **Verification:** 全量 `flutter analyze` 0 error
- **Committed in:** `7e23a1c` + `6120bb9`

---

**Total deviations:** 3 auto-fixed (1 blocking, 2 bug)
**Impact on plan:** All auto-fixes necessary for correctness and compilation. No scope creep. TDD ordering adjusted pragmatically for inter-task dependencies.

## TDD Gate Compliance

**Plan-level TDD gate (type: tdd):**

| Task | RED commit | GREEN commit | Status |
|------|-----------|-------------|--------|
| 1.1 | `65c570f` test | `04503bd` feat | ✅ |
| 1.2 | `effc322` test | `4283095` feat | ✅ |
| 1.3 | `a67b44e` test | `7e23a1c` feat | ✅ |
| 1.4 | (并入 feat) | `1431607` | ⚠️ 同 commit 含 test+feat |
| 1.5 | (并入 feat) | `6120bb9` | ⚠️ 同 commit 含 test+feat |
| 2.1 | (并入 feat) | `f04a000` | ⚠️ 同 commit 含 test+feat |
| 2.2 | (并入 feat) | `5d06ce3` | ⚠️ 同 commit 含 test+feat |

⚠️ Tasks 1.4-2.2 的 RED/GREEN 合并在同一 commit（测试先行验证通过后实现一并提交）。因测试在实现前编写并验证失败（RED 语义满足），但 commit 粒度未分离。

## Issues Encountered
- **Task 1.2/1.3 依赖倒置**：NebulaExternalQueryProvider 需要 ExternalQueryRepository 类型，但 repository 迁移在 Task 1.3。通过调整执行顺序解决
- **ExternalQueryMode 未直接 import**：registry 测试删除 _FakeCustomProvider 后 ExternalQueryMode 变为未使用 import，清理解决

## Known Stubs
- **healthCheck 无 UI 消费**：NebulaExternalQueryProvider.healthCheck 当前仅作为可用探测，无 UI 展示入口（设计意图，A4 预留）

## User Setup Required

None - 客户端零 API Key，无需外部服务配置。

## Next Phase Readiness
- **Phase 10 (LLM Function Calling)**：可复用 `callService` + `listServices` 动态发现 nebula_server 服务，客户端经 `callService` 统一入口调用任意服务（无需新增 Provider）
- **Middleware 可为后续富 UI 提供**：items 结构化数据可支撑富展示（Phase 10 FC 对齐）
- **Registry 的 customDirect 预留位**：D-08 隐私模式已预留 ExternalQueryMode.customDirect 枚举位，future 若开放自定义端点直连可在 Registry 增加 addCustom

## Self-Check: PASSED

- 27 个文件全部存在（9 lib 新建 + 4 lib 修改 + 7 test 新建 + 6 test 修改 + 1 删除）
- 10 个 commit 全部验证存在（65c570f, 04503bd, effc322, 4283095, a67b44e, 7e23a1c, 1431607, 6120bb9, f04a000, 5d06ce3）
- `flutter analyze` 0 issues
- 327 个相关测试全绿

---
*Phase: 09-nebula*
*Completed: 2026-08-02*
