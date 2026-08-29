/// 自定义端点云端 Runtime（OpenAI-compatible，CLOUD-04 / D-15 C1 收敛）。
///
/// 实现 [LlmRuntime]，复用 OpenAI 协议（`/chat/completions` + `tools` 兼容）。
/// [supportsPlanning] 与 [isPlanningImplemented] 均 `true`（C1 收敛）。
/// **默认不注册**由 [CloudProviderRegistry] 保证（本类不参与 registerBuiltins）。
///
/// 本文件为纯 Dart，仅封装 HTTP，**不引 AgentTracer**（D1 安全红线）。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_protocol.dart'
    show extractOpenAiMessage, validateEndpointScheme;
import 'package:nebula_flutter/core/services/llm/provider/sse_event_parser.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 自定义端点云端 Runtime（OpenAI-compatible）。
class CustomRuntime extends LlmRuntime {
  final ProviderConfig _config;
  final Dio _dio;

  /// 当前在途请求的取消令牌（每次 [generate] 新建，非单例）。
  ///
  /// 取消语义对齐 [LlmRuntime.cancel] 契约「取消当前进行中的生成」：仅取消
  /// 正在执行的这一次请求，不污染后续 [generate]。Dio 对已 cancel 的
  /// [CancelToken] 在下一次请求会立即抛 [DioException]，故绝不能用单例字段
  /// 永久取消——否则一次取消会打挂后续所有云端推理（智能回复 + AI 助手）。
  CancelToken? _activeCancelToken;

  final bool _supportsStructuredOutput;

  /// 思考链输出出口（后续拓展点）。
  ///
  /// DeepSeek 推理模型（R1 系）把思考过程输出在 SSE `delta.reasoning_content`。
  /// **默认不进气泡**（思考链不展示给用户）；注入本回调后可按需消费
  /// （思考指示器 / 审计日志 / 折叠区等）。回调在每次收到 reasoning chunk 时
  /// 同步触发，与 content 的 yield 互斥（同一 delta 只走其一）。
  final void Function(String chunk)? onReasoningChunk;

  /// 当前轮原生工具定义（Phase 10 原生 fc，经 [setTools] 注入）。
  /// 状态性：ReAct 循环串行调用，非重入安全。
  List<Map<String, dynamic>> _tools = const [];

  /// 云端默认超时（P1）：connect 15s / receive 120s。
  ///
  /// Dio 语义下 receiveTimeout 是**相邻数据块之间**的最大间隔：非流式等价
  /// 整包时长上限，SSE 流式下退化为「卡死检测」（每 chunk 间隔上限），
  /// 消除慢端点/挂死连接的无限等待。
  static const _connectTimeout = Duration(seconds: 15);
  static const _receiveTimeout = Duration(seconds: 120);

  CustomRuntime(
    this._config, {
    Dio? dio,
    bool supportsStructuredOutput = false,
    this.onReasoningChunk,
  }) : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: _connectTimeout,
              receiveTimeout: _receiveTimeout,
            ),
          ),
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
    // P1 SSE 流式：优先流式（TTFB 提前 + 心跳保活防代理空闲超时掐断）；
    // 端点忽略 stream 参数回整包时由 content-type 兜底降级（见下）。
    body['stream'] = true;

    // 每次请求新建取消令牌：cancel() 只取消「本次在途」请求，不污染后续推理。
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    final response = await _dio.post<ResponseBody>(
      endpoint,
      data: body,
      options: Options(
        responseType: ResponseType.stream,
        headers: {
          'Authorization': 'Bearer ${_config.apiKey}',
          'Content-Type': 'application/json',
        },
      ),
      cancelToken: cancelToken,
    );

    final rawBody = response.data;
    if (rawBody == null) return;
    final contentType = response.headers.value(Headers.contentTypeHeader) ?? '';
    if (!contentType.contains('text/event-stream')) {
      // 兼容兜底：端点忽略 stream 参数回整包 JSON（自建弱端点常见），
      // 按原有整包语义解析（行为与 SSE 前版本完全一致）。
      final decoded = await _decodeWholeJson(rawBody);
      if (decoded == null) return;
      // Phase 10 原生 fc（10-B）：模型注入 tools 后可能返回
      // `message.tool_calls`（原生并行工具调用）。优先 yield tool_calls
      // （文本承载结构化，供 adapter 反解析 `tool_calls[]`）；无 tool_calls
      // 时回落 content 文本（收敛/普通回复）。
      final message = extractOpenAiMessage(decoded);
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
      return;
    }
    yield* _consumeOpenAiSse(
      rawBody.stream,
      // 结构化意图（tools/schema 非空）时缓冲 text 到流结束再定输出顺序，
      // 保持「tool_calls 优先、text 丢弃」的整包语义（流式 text 先流出、
      // tool_calls 后到时无法撤回，会拼脏文本破坏 adapter 解析）；
      // 纯文本轮真流式逐块 yield（B' 打字机前置）。
      bufferText: _tools.isNotEmpty || outputSchema != null,
    );
  }

  /// 读完整 [ResponseBody] 并解析为 JSON 对象（非 SSE 兜底路径）。
  static Future<Map<String, dynamic>?> _decodeWholeJson(
    ResponseBody body,
  ) async {
    try {
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in body.stream) {
        bytes.add(chunk);
      }
      final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on Object {
      return null;
    }
  }

  /// 消费 OpenAI SSE 流：`choices[0].delta` 增量。
  ///
  /// - 文本：`delta.content` 分片。`bufferText=true` 时累积到流结束一次性
  ///   yield（无 tool 时）；`false` 时逐块即时 yield（真流式）。
  /// - 工具：`delta.tool_calls[]` 按 `index` 聚合（`function.arguments` 为
  ///   增量 JSON 字符串片段须拼接），流结束按 index 序一次性
  ///   `yield {'tool_calls': [...]}`（对齐整包版 adapter 契约）；
  ///   出现任何 tool 分片后 text 全部丢弃（整包语义：tool_calls 优先）。
  /// - `data: [DONE]` 终止；单事件 JSON 损坏跳过不中断整流。
  Stream<String> _consumeOpenAiSse(
    Stream<Uint8List> byteStream, {
    required bool bufferText,
  }) async* {
    final toolCalls = <int, Map<String, dynamic>>{};
    var sawToolCall = false;
    final textBuffer = StringBuffer();
    await for (final payload in sseDataLines(byteStream)) {
      if (payload == '[DONE]') break;
      final Map<String, dynamic> event;
      try {
        final decoded = jsonDecode(payload);
        if (decoded is! Map<String, dynamic>) continue;
        event = decoded;
      } on FormatException {
        continue; // 单事件损坏跳过，不中断整流
      }
      final choices = event['choices'];
      if (choices is! List || choices.isEmpty) continue;
      final choice = choices.first;
      if (choice is! Map<String, dynamic>) continue;
      final delta = choice['delta'];
      if (delta is! Map<String, dynamic>) continue;
      // DeepSeek 推理模型（R1 系 / deepseek-v4-flash 等）把思考链输出在
      // `reasoning_content`，`content` 全程为 null、仅流结束前可能补空串。
      // 处理约定：
      // - `content` 非空 → 正常进文本流（气泡正文，逐 chunk 透传打字机）；
      // - `content` 空但有 `reasoning_content` → **不进气泡**，走可选出口
      //   [onReasoningChunk]（思考链默认不展示，供思考指示器/审计等后续扩展）；
      // - 未注入出口时 reasoning 被丢弃（避免思考链污染正文）。
      // 注意：若整轮 content 恒空（模型思考异常截断），正文为空属可接受的
      // 降级（maxTokens 已按 runtime 放大，正常推理模型必有正文）。
      final content = delta['content'];
      final reasoning = delta['reasoning_content'];
      if (content is String && content.isNotEmpty) {
        if (sawToolCall) continue; // tool 优先语义：后续 text 丢弃
        if (bufferText) {
          textBuffer.write(content);
        } else {
          yield content;
        }
      } else if (reasoning is String && reasoning.isNotEmpty) {
        onReasoningChunk?.call(reasoning);
      }
      final tc = delta['tool_calls'];
      if (tc is List && tc.isNotEmpty) {
        sawToolCall = true;
        for (final raw in tc) {
          if (raw is! Map<String, dynamic>) continue;
          final index = raw['index'] is int ? raw['index']! as int : 0;
          final slot = toolCalls.putIfAbsent(
            index,
            () => <String, dynamic>{
              'type': 'function',
              'function': <String, dynamic>{'name': '', 'arguments': ''},
            },
          );
          final id = raw['id'];
          if (id is String && id.isNotEmpty) slot['id'] = id;
          final function = raw['function'];
          if (function is Map<String, dynamic>) {
            final fn = slot['function'] as Map<String, dynamic>;
            final name = function['name'];
            if (name is String && name.isNotEmpty) fn['name'] = name;
            final args = function['arguments'];
            if (args is String) {
              fn['arguments'] = (fn['arguments'] as String) + args;
            }
          }
        }
      }
    }
    if (toolCalls.isNotEmpty) {
      final ordered = toolCalls.keys.toList()..sort();
      yield jsonEncode({
        'tool_calls': [for (final i in ordered) toolCalls[i]],
      });
      return;
    }
    if (bufferText && textBuffer.isNotEmpty) {
      yield textBuffer.toString();
    }
  }

  @override
  void cancel() {
    // 仅取消「当前在途」请求的令牌（若存在且未取消）。不持单例永久取消——
    // 见 [_activeCancelToken] 注释，避免一次取消打挂后续所有云端推理。
    final active = _activeCancelToken;
    if (active != null && !active.isCancelled) {
      active.cancel('CustomRuntime cancelled');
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
      return const LlmEndpointStatus.unavailable(LlmUnavailableReason.noApiKey);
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
    // 注意：云端 runtime 实例由 [llmRuntimeFactoryProvider]（keepAlive 单例）
    // 持有并复用，端点切换时旧实例经 [activeLlmRuntimeProvider] 的 ref.listen
    // 调用本方法彻底释放——关闭后该实例不再被复用，故可安全 force 关闭。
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
