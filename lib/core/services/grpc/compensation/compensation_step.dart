import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';

/// 补偿上下文：步骤间共享数据 + 错误收集。
///
/// 步骤 1 产出 `ctx.set('convListResp', resp)`，步骤 2/4 消费。
/// 各步错误统一累计到 [errors]，由步骤 5（收尾）读取。
class CompensationContext {
  /// ProviderContainer，供 Step 通过 `ctx.container.read(xxxProvider)` 访问 Provider。
  final ProviderContainer container;

  /// 重连成功事件。
  final ReconnectSuccessEvent event;

  /// 补偿流程开始时间。
  final DateTime startedAt;

  /// 步骤间共享数据（按 key 存取）。
  final Map<String, dynamic> _shared = {};

  /// 各步错误收集（key = step.name，value = 异常对象）。
  final Map<String, Object> errors = {};

  CompensationContext({
    required this.container,
    required this.event,
    required this.startedAt,
  });

  /// 读取步骤间共享数据。
  T? get<T>(String key) => _shared[key] as T?;

  /// 写入步骤间共享数据，供后续步骤消费。
  void set<T>(String key, T value) => _shared[key] = value;
}

/// 补偿步骤接口。每个 Feature 实现自己的步骤，自包含补偿逻辑。
///
/// 新增补偿步骤只需：
/// 1. 实现 [CompensationStep]；
/// 2. 加入 `compensationStepsProvider` 注册表。
/// 无需修改 [ReconnectCompensationService]。
///
/// 步骤间数据通过 [CompensationContext] 的 `get/set` 传递。
abstract class CompensationStep {
  /// 步骤名（用于 [CompensationContext.errors] 的 key + 日志）。
  String get name;

  /// 执行补偿。
  ///
  /// 实现者可通过 `ctx.container.read(xxxProvider)` 访问 Provider，
  /// 通过 `ctx.get<T>(key)` 消费前序步骤的产出，
  /// 通过 `ctx.set<T>(key, value)` 产出供后续步骤消费的数据。
  ///
  /// 抛出的异常由 Service 统一 catch 并记入 `ctx.errors`，不中断后续步骤。
  Future<void> execute(CompensationContext ctx);
}
