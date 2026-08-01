/// 默认模型选择策略（CLOUD-06 / C1 收敛）。
///
/// 三种模式决定 [LlmRuntime] 的本地 / 云端路由：
/// - [ModelSelectionMode.localOnly]：始终用本地 Runtime。
/// - [ModelSelectionMode.specificCloud]：始终用云端 Runtime。
/// - [ModelSelectionMode.adaptive]：当云端 Runtime 真实支持规划
///   （`isPlanningImplemented == true`）时用云端，否则回落本地。
///
/// 纯 Dart 不可变模型 + [resolve]，持久化经 [default_model_selector_notifier.dart]。
/// 本文件不 import flutter / riverpod，保持可独立单测。
library;

import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// 默认模型选择模式。
enum ModelSelectionMode {
  /// 始终用本地（llama.cpp 等）。
  localOnly,

  /// 始终用云端 Provider。
  specificCloud,

  /// 云端支持规划则用云端，否则回落本地（C1 收敛）。
  adaptive,
}

/// 默认模型选择配置（纯数据，不可变）。
final class DefaultModelSelector {
  final ModelSelectionMode mode;

  /// `specificCloud` 时指定的 Provider id。
  final String? cloudProviderId;

  /// `specificCloud` 时指定的云端模型名。
  final String? cloudModelName;

  const DefaultModelSelector({
    this.mode = ModelSelectionMode.localOnly,
    this.cloudProviderId,
    this.cloudModelName,
  });

  /// 返回不可变副本。
  DefaultModelSelector copyWith({
    ModelSelectionMode? mode,
    String? cloudProviderId,
    String? cloudModelName,
  }) {
    return DefaultModelSelector(
      mode: mode ?? this.mode,
      cloudProviderId: cloudProviderId ?? this.cloudProviderId,
      cloudModelName: cloudModelName ?? this.cloudModelName,
    );
  }

  /// 决策：给定 [localRuntime] 与 [cloudRuntime]，按 [mode] 返回路由目标。
  ///
  /// - `localOnly` → [localRuntime]
  /// - `specificCloud` → [cloudRuntime]
  /// - `adaptive` → [cloudRuntime] 真实支持规划则用云端，否则回落本地。
  LlmRuntime resolve(LlmRuntime localRuntime, LlmRuntime cloudRuntime) {
    switch (mode) {
      case ModelSelectionMode.localOnly:
        return localRuntime;
      case ModelSelectionMode.specificCloud:
        return cloudRuntime;
      case ModelSelectionMode.adaptive:
        return cloudRuntime.isPlanningImplemented ? cloudRuntime : localRuntime;
    }
  }

  /// 序列化为 JSON（SharedPreferences 持久化用）。
  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        if (cloudProviderId != null) 'cloudProviderId': cloudProviderId,
        if (cloudModelName != null) 'cloudModelName': cloudModelName,
      };

  /// 从 JSON 容错反序列化（缺字段/非法值回退默认，不抛）。
  factory DefaultModelSelector.fromJson(Map<String, dynamic> json) {
    final mode = () {
      final raw = json['mode'];
      if (raw is String) {
        for (final m in ModelSelectionMode.values) {
          if (m.name == raw) return m;
        }
      }
      return ModelSelectionMode.localOnly;
    }();
    return DefaultModelSelector(
      mode: mode,
      cloudProviderId: json['cloudProviderId'] as String?,
      cloudModelName: json['cloudModelName'] as String?,
    );
  }
}

/// SharedPreferences 存储键（集中定义）。
const String kDefaultModelSelectorKey = 'default_model_selector';
