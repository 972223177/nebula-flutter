/// Cloud Provider 抽象与数据契约（CLOUD-01 / CLOUD-04）。
///
/// 云端 LLM Provider 的统一契约：`id` / `name` / `defaultEndpoint` 元数据 +
/// `testConnection` / `listModels` / `createRuntime` 三个能力方法。业务层
/// （PolishSkill / ReplySkill / AssistantSession）经 [createRuntime] 返回的
/// [LlmRuntime] 统一入口接入云端 Runtime，**零改动**。
///
/// 本文件为纯 Dart，**不 import package:flutter**（[ProviderConfig] /
/// [CloudModelInfo] / [TestResult] 为轻量值对象）。
library;

import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// Provider 类型（UI initialType 中转用；协议维度见 [ProviderProtocol]）。
///
/// OpenAI 内置已删（chat/completions 形态由 [ProviderProtocol.custom] 经
/// [CustomEndpointProvider] 覆盖），故枚举不含 openai。
enum ProviderType {
  /// Anthropic（tool use，走 tools 字段；VPN 直连 Claude 入口）。
  anthropic,

  /// 自定义端点（OpenAI-compatible，DeepSeek / 智谱 / Qwen / vLLM 等）。
  custom,
}

/// Provider 协议类型（UI 选择器用，CLOUD-07 扩展）。
///
/// 用户在「添加 Provider」时按**协议**选择，而非按厂商：
/// - [responsesApi]：OpenAI Responses API（原生直连，不转换格式）。
/// - [chatCompletions]：Chat Completions 协议（OpenAI 系）。
/// - [anthropicMessages]：Anthropic Messages 协议。
///
/// 注：本项目所有 [LlmRuntime] 统一返回 `Stream<String>`（文本流），结构化
/// 输出经各协议自身的受控解码（OpenAI/Custom 的 `response_format: json_schema`、
/// Anthropic 的 `tools`、本地 GBNF）。**无需**跨协议格式转换（不存在
/// Responses↔Chat 互转的 adapter）。
enum ProviderProtocol {
  /// OpenAI Responses API（原生直连，不转换格式）。
  responsesApi,

  /// Chat Completions 协议（OpenAI 系）。
  chatCompletions,

  /// Anthropic Messages 协议。
  anthropicMessages,

  /// 自定义端点（OpenAI-compatible）。
  custom,
}

/// 协议 → 展示名。
extension ProviderProtocolLabel on ProviderProtocol {
  String get label => switch (this) {
        ProviderProtocol.responsesApi => 'Responses API',
        ProviderProtocol.chatCompletions => 'Chat Completions',
        ProviderProtocol.anthropicMessages => 'Anthropic Messages',
        ProviderProtocol.custom => 'Custom',
      };

      String get description => switch (this) {
        ProviderProtocol.responsesApi => 'OpenAI 原生 Responses，直连不转换',
        ProviderProtocol.chatCompletions => 'OpenAI 系 Chat Completions',
        ProviderProtocol.anthropicMessages => 'Anthropic Messages',
        ProviderProtocol.custom => '自定义端点（OpenAI-compatible）',
      };

  /// 协议 → providerId（映射到注册表）。
  ///
  /// OpenAI 内置已删（chat/completions 形态由 [CustomEndpointProvider] 覆盖），
  /// 故 [responsesApi] / [chatCompletions] 均映射到 `'custom'`。
  /// [anthropicMessages] 映射到 `'anthropic'`（AnthropicProvider 保留，VPN 直连
  /// Claude 需其独立 `/messages` 实现）。
  String get providerId => switch (this) {
        ProviderProtocol.responsesApi => 'custom',
        ProviderProtocol.chatCompletions => 'custom',
        ProviderProtocol.anthropicMessages => 'anthropic',
        ProviderProtocol.custom => 'custom',
      };
}

/// 一次 Provider 连接所需的临时配置。
///
/// 仅作为从 UI / 存储 → [LlmRuntime] 的**临时**传输载体（D-08 安全红线）：
/// 不入全局 Provider、不日志、不持久化明文。
class ProviderConfig {
  final String providerId;
  final String apiKey;
  final String endpoint;
  final String modelName;

  const ProviderConfig({
    required this.providerId,
    this.apiKey = '',
    this.endpoint = '',
    this.modelName = '',
  });

  ProviderConfig copyWith({
    String? providerId,
    String? apiKey,
    String? endpoint,
    String? modelName,
  }) {
    return ProviderConfig(
      providerId: providerId ?? this.providerId,
      apiKey: apiKey ?? this.apiKey,
      endpoint: endpoint ?? this.endpoint,
      modelName: modelName ?? this.modelName,
    );
  }
}

/// 云端模型信息（CLOUD-02）。
///
/// 命名规避与 `lib/core/services/llm/model_info.dart` 本地 `ModelInfo` 的
/// 同包命名冲突（字段语义不同：本类为云端模型 id/label/contextWindow）。
class CloudModelInfo {
  final String id;
  final String label;
  final int contextWindow;

  const CloudModelInfo({
    required this.id,
    required this.label,
    this.contextWindow = 0,
  });
}

/// 测试连接结果（≤1 秒返回成功/失败 + 延迟）。
class TestResult {
  final bool ok;
  final Duration latency;
  final String? error;

  const TestResult({
    required this.ok,
    required this.latency,
    this.error,
  });
}

/// 云端 LLM Provider 抽象。
abstract class CloudProvider {
  /// 唯一标识（openai / anthropic / custom）。
  String get id;

  /// 展示名（OpenAI / Anthropic / Custom）。
  String get name;

  /// 默认端点（UI 作为输入 hint；custom 为空串由用户输入）。
  String get defaultEndpoint;

  /// 测试连接：发最小 hello，≤1 秒返回成功/失败 + 延迟。
  Future<TestResult> testConnection(ProviderConfig config);

  /// 拉取可用模型列表。
  Future<List<CloudModelInfo>> listModels(ProviderConfig config);

  /// 依据 [config] 创建实现 [LlmRuntime] 的云端 Runtime。
  ///
  /// 返回类型为 [LlmRuntime] 接口，不依赖 [CloudRuntime] 骨架具体类。
  LlmRuntime createRuntime(ProviderConfig config);

  /// 是否保证结构化输出（CLOUD-08 capability gate）。
  ///
  /// OpenAI/Anthropic 原生 Structured Outputs 保证干净 JSON；Custom/弱模型
  /// 可能忽略 `response_format`，无法保证。此位传给 [createRuntime] 产出的
  /// Runtime，供 [AgentHub] 决定是否路由结构化规划任务。
  bool get supportsStructuredOutput;
}
