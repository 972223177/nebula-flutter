/// 自定义端点云端 Runtime（OpenAI-compatible，CLOUD-04 / D-15 C1 收敛）。
///
/// 实现 [LlmRuntime]，复用 OpenAI 协议（`/chat/completions` + `tools` 兼容）。
/// [supportsPlanning] 与 [isPlanningImplemented] 均 `true`（C1 收敛）。
/// **默认不注册**由 [CloudProviderRegistry] 保证（本类不参与 registerBuiltins）。
///
/// 本文件为纯 Dart，仅封装 HTTP，**不引 AgentTracer**（D1 安全红线）。
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_protocol.dart'
    show extractOpenAiMessage, validateEndpointScheme;
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 自定义端点云端 Runtime（OpenAI-compatible）。
class CustomRuntime extends LlmRuntime {
  final ProviderConfig _config;
  final Dio _dio;
  final CancelToken _cancelToken = CancelToken();
  final bool _supportsStructuredOutput;

  /// 当前轮原生工具定义（Phase 10 原生 fc，经 [setTools] 注入）。
  /// 状态性：ReAct 循环串行调用，非重入安全。
  List<Map<String, dynamic>> _tools = const [];

  CustomRuntime(
    this._config, {
    Dio? dio,
    bool supportsStructuredOutput = false,
  })  : _dio = dio ?? Dio(),
        // ignore: prefer_initializing_formals —— 私有字段无法用命名 `this._x` 初化。
        _supportsStructuredOutput = supportsStructuredOutput;

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    final endpoint = '${_config.endpoint}/chat/completions';
    final body = <String, dynamic>{
      'model': _config.modelName,
      'messages': messages
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(),
      'max_tokens': maxTokens,
      'temperature': temp,
      // WR-04：OpenAI-compatible 将 penalty 映射为 presence_penalty（0~2）。
      'presence_penalty': penalty.clamp(0.0, 2.0),
    };
    // 仅当 runtime 保证结构化输出（supportsStructuredOutput==true）时才注入
    // `response_format: json_schema`。此前无条件注入绕过了 CLOUD-08 capability
    // gate：不支持该参数（如 DeepSeek 对 json_schema 类型直接返回 HTTP 400
    // "this response_format type is unavailable now"）的端点会在整轮请求上 400，
    // 导致 AI 助手聊天不可用（测试连接因请求体不含 response_format 而正常通过）。
    // 不注入时模型输出回退为普通文本 / 原生 tool_calls（经 setTools 注入），
    // 由 [OpenAiToolAdapter.parseReActStep] 把普通文本视为收敛（ReActFinish）。
    if (outputSchema != null && _supportsStructuredOutput) {
      body['response_format'] = {
        'type': 'json_schema',
        'json_schema': {
          'name': 'structured_output',
          'schema': outputSchema.toJsonSchema(),
        },
      };
    }
    // Phase 10 原生 fc：setTools 注入的工具定义非空时写入 `tools`，让云端
    // 模型输出原生 `tool_calls[]`（OpenAI 支持 response_format + tools 并存）。
    if (_tools.isNotEmpty) {
      body['tools'] = _tools;
    }

    final response = await _dio.post<Map<String, dynamic>>(
      endpoint,
      data: body,
      options: Options(
        headers: {
          'Authorization': 'Bearer ${_config.apiKey}',
          'Content-Type': 'application/json',
        },
      ),
      cancelToken: _cancelToken,
    );

    // Phase 10 原生 fc（10-B）：模型注入 tools 后可能返回 `message.tool_calls`
    // （原生并行工具调用）。优先 yield tool_calls（文本承载结构化，供 adapter
    // 反解析 `tool_calls[]`）；无 tool_calls 时回落 content 文本（收敛/普通回复）。
    final message = extractOpenAiMessage(response.data);
    if (message != null) {
      final toolCalls = message['tool_calls'];
      if (toolCalls is List && toolCalls.isNotEmpty) {
        yield jsonEncode({'tool_calls': toolCalls});
        return;
      }
      final text = message['content'];
      if (text is String && text.isNotEmpty) {
        yield text;
      }
    }
  }

  @override
  void cancel() {
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel('CustomRuntime cancelled');
    }
  }

  @override
  void setTools(List<Map<String, dynamic>> tools) {
    _tools = List<Map<String, dynamic>>.unmodifiable(tools);
  }

  @override
  bool get supportsPlanning => true;

  @override
  bool get isPlanningImplemented => true;

  /// CLOUD-08 capability gate：Custom 弱模型可能忽略 `response_format`，无法
  /// 保证结构化输出 → 不路由 schema 任务（回落 IntentMap，避免脏输出静默空计划）。
  /// 由 [CustomEndpointProvider] 的 `supportsStructuredOutput` 注入。
  @override
  bool get supportsStructuredOutput => _supportsStructuredOutput;

  @override
  bool get isLocal => false;

  @override
  Future<LlmEndpointStatus> checkStatus() async {
    // 云端端点：key/endpoint 维度，纯探测不发起网络请求。
    if (_config.apiKey.trim().isEmpty) {
      return const LlmEndpointStatus.unavailable(
        LlmUnavailableReason.noApiKey,
      );
    }
    final endpoint = _config.endpoint.trim();
    if (endpoint.isEmpty || validateEndpointScheme(endpoint) != null) {
      return const LlmEndpointStatus.unavailable(
        LlmUnavailableReason.invalidEndpoint,
      );
    }
    return const LlmEndpointStatus.available();
  }

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    // 云端端点无需加载，noop（忽略 chatModel 入参，保证覆写签名兼容）。
  }

  @override
  Future<void> releaseResources() async {
    // 云端端点完全释放：先取消在途请求（与 [cancel] 一致），再关闭 [Dio]
    // 连接池释放 HTTP keep-alive 套接字与待处理请求，避免切换后资源泄漏。
    // 云端 runtime 由 [CloudProvider.createRuntime] 每次新建，关闭后该实例
    // 不再被复用，故可安全 force 关闭。
    cancel();
    try {
      _dio.close(force: true);
    } catch (e, st) {
      // 关闭失败不阻断端点切换，仅记录。
      // ignore: avoid_print
      print('[CustomRuntime] releaseResources 关闭 Dio 失败：$e\n$st');
    }
  }
}
