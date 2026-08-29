/// Anthropic 云端 Runtime（CLOUD-03 / D-15 C1 收敛）。
///
/// 实现 [LlmRuntime]，走 Anthropic Messages API（`x-api-key` header +
/// `anthropic-version`）。tool use 经 `tools` 字段（初版仅保证 [LlmRuntime]
/// 契约可用，不完整实现所有 Claude 特性，见 CONTEXT D-05 初版范围）。
/// [supportsPlanning] 与 [isPlanningImplemented] 均 `true`（C1 收敛）。
///
/// 本文件为纯 Dart，仅封装 HTTP，**不引 AgentTracer**（D1 安全红线）。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/sse_event_parser.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// Anthropic 云端 Runtime。
class AnthropicRuntime extends LlmRuntime {
  final ProviderConfig _config;
  final Dio _dio;

  /// 当前在途请求的取消令牌（每次 [generate] 新建，非单例）。
  ///
  /// 取消语义对齐 [LlmRuntime.cancel] 契约「取消当前进行中的生成」：仅取消
  /// 正在执行的这一次请求，不污染后续 [generate]。Dio 对已 cancel 的
  /// [CancelToken] 在下一次请求会立即抛 [DioException]，故绝不能用单例字段
  /// 永久取消——否则一次取消会打挂后续所有云端推理（智能回复 + AI 助手）。
  CancelToken? _activeCancelToken;

  /// 当前轮原生工具定义（Phase 10 原生 fc，经 [setTools] 注入）。
  /// 状态性：ReAct 循环串行调用，非重入安全。
  List<Map<String, dynamic>> _tools = const [];

  /// 云端默认超时（P1）：connect 15s / receive 120s。
  ///
  /// Dio 语义下 receiveTimeout 是**相邻数据块之间**的最大间隔：非流式等价
  /// 整包时长上限，SSE 流式下退化为「卡死检测」（每 chunk 间隔上限）。
  static const _connectTimeout = Duration(seconds: 15);
  static const _receiveTimeout = Duration(seconds: 120);

  AnthropicRuntime(this._config, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: _connectTimeout,
              receiveTimeout: _receiveTimeout,
            ),
          );

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    final endpoint = '${_config.endpoint}/messages';
    final body = <String, dynamic>{
      'model': _config.modelName,
      'max_tokens': maxTokens,
      'temperature': temp,
      // Anthropic Messages API **不支持** presence_penalty / frequency_penalty，
      // 发送未知参数会返回 400，故不写入请求体（CR：WR-04 修复曾误加导致
      // 整个 Anthropic 生成 400）。penalty 为 OpenAI 专属采样参数，Anthropic
      // 无等价映射，此处有意忽略（初版范围，见 CONTEXT D-05）。
      'messages': messages
          .map((m) => {'role': m.role, 'content': m.content})
          .toList(),
    };
    // Phase 10 原生 fc：setTools 注入的 `_tools` 非空时优先写 `_tools`（真正的
    // 多工具），不再把 outputSchema 映射为单一 `structured_output`（避免双重 tool
    // 冲突）。outputSchema 契约仍由上层（ReAct 判别式）经 tool 的 input_schema 约束。
    if (_tools.isNotEmpty) {
      body['tools'] = _tools;
    } else if (outputSchema != null) {
      // tool use 初版：无 setTools 时 outputSchema 非空映射为单一 tool（契约可用）。
      body['tools'] = [
        {
          'name': 'structured_output',
          'input_schema': outputSchema.toJsonSchema(),
        },
      ];
    }
    // P1 SSE 流式：TTFB 提前 + 心跳保活；端点忽略 stream 回整包时由
    // content-type 兜底降级（见下）。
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
          'x-api-key': _config.apiKey,
          'anthropic-version': '2023-06-01',
          'Content-Type': 'application/json',
        },
      ),
      cancelToken: cancelToken,
    );

    final rawBody = response.data;
    if (rawBody == null) return;
    final contentType = response.headers.value(Headers.contentTypeHeader) ?? '';
    if (!contentType.contains('text/event-stream')) {
      // 兼容兜底：端点忽略 stream 参数回整包 JSON，按原有整包语义解析
      // （行为与 SSE 前版本完全一致）。
      final data = await _decodeWholeJson(rawBody);
      if (data == null) return;
      final content = data['content'] as List<dynamic>? ?? const [];
      // Phase 10 原生 fc：先收集所有 tool_use 块，若有则**一次 yield 完整
      // `{content:[...]}` JSON**（匹配 AnthropicToolAdapter._parseToolCallsFromJson
      // 期望的 `decoded['content']` 结构，支持并行多 tool_use）；否则照常逐个
      // yield text 块。
      final toolUseBlocks = <Map<String, dynamic>>[
        for (final block in content)
          if (block is Map<String, dynamic> && block['type'] == 'tool_use')
            block,
      ];
      if (toolUseBlocks.isNotEmpty) {
        yield jsonEncode({'content': toolUseBlocks});
        return;
      }
      for (final block in content) {
        if (block is Map<String, dynamic> && block['type'] == 'text') {
          final text = block['text'];
          if (text is String && text.isNotEmpty) {
            yield text;
          }
        }
      }
      return;
    }
    yield* _consumeAnthropicSse(
      rawBody.stream,
      // 结构化意图（tools/schema 非空）时缓冲 text 到流结束再定输出顺序，
      // 保持「tool_use 优先、text 丢弃」的整包语义；纯文本轮真流式。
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

  /// 消费 Anthropic SSE 流（事件经 `type` 字段判别）。
  ///
  /// - 文本：`content_block_delta` 的 `text_delta`。`bufferText=true` 时累积
  ///   到流结束一次性 yield（无 tool_use 时）；`false` 时逐块即时 yield。
  /// - 工具：`content_block_start`（`type=tool_use`，含 id/name）开块，
  ///   `input_json_delta.partial_json` 增量拼接 arguments，`content_block_stop`
  ///   落块（input= jsonDecode(拼接串)，损坏兜底 `{}`）；流结束若存在
  ///   tool_use 块则**一次 yield `{'content':[...]}`**（对齐整包版 adapter
  ///   契约），且任何 tool_use 出现后 text 全部丢弃（整包语义）。
  /// - `message_stop` 终止；单事件 JSON 损坏跳过不中断整流。
  Stream<String> _consumeAnthropicSse(
    Stream<Uint8List> byteStream, {
    required bool bufferText,
  }) async* {
    final toolBlocks = <Map<String, dynamic>>[];
    Map<String, dynamic>? currentToolUse;
    var sawToolUse = false;
    final textBuffer = StringBuffer();
    void finalizeCurrentTool() {
      final tool = currentToolUse;
      if (tool == null) return;
      final rawJson = tool.remove('_inputJson') as String? ?? '';
      dynamic input = const {};
      try {
        if (rawJson.isNotEmpty) input = jsonDecode(rawJson);
      } on FormatException {
        // arguments 增量拼接损坏（弱模型输出截断）兜底空对象。
      }
      tool['input'] = input;
      toolBlocks.add(tool);
      currentToolUse = null;
    }

    await for (final payload in sseDataLines(byteStream)) {
      final Map<String, dynamic> event;
      try {
        final decoded = jsonDecode(payload);
        if (decoded is! Map<String, dynamic>) continue;
        event = decoded;
      } on FormatException {
        continue; // 单事件损坏跳过，不中断整流
      }
      switch (event['type'] as String? ?? '') {
        case 'content_block_start':
          final block = event['content_block'];
          if (block is Map<String, dynamic> && block['type'] == 'tool_use') {
            sawToolUse = true;
            currentToolUse = <String, dynamic>{
              'type': 'tool_use',
              'id': block['id'],
              'name': block['name'],
              '_inputJson': '',
            };
          }
        case 'content_block_delta':
          final delta = event['delta'];
          if (delta is! Map<String, dynamic>) break;
          final deltaType = delta['type'] as String? ?? '';
          if (deltaType == 'text_delta') {
            final text = delta['text'];
            if (text is String && text.isNotEmpty && !sawToolUse) {
              if (bufferText) {
                textBuffer.write(text);
              } else {
                yield text;
              }
            }
          } else if (deltaType == 'input_json_delta') {
            final partial = delta['partial_json'];
            if (partial is String && currentToolUse != null) {
              currentToolUse!['_inputJson'] =
                  (currentToolUse!['_inputJson'] as String? ?? '') + partial;
            }
          }
        case 'content_block_stop':
          finalizeCurrentTool();
        case 'message_stop':
          // 服务端显式终止：停止消费（保持已聚合状态进 finalize）。
          break;
      }
    }
    finalizeCurrentTool(); // 异常流未 stop 的悬挂块兜底。
    if (toolBlocks.isNotEmpty) {
      yield jsonEncode({'content': toolBlocks});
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
      active.cancel('AnthropicRuntime cancelled');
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

  /// Anthropic Messages tools 强制结构化输出，保证干净 JSON。
  @override
  bool get supportsStructuredOutput => true;

  @override
  bool get isLocal => false;

  @override
  Future<LlmEndpointStatus> checkStatus() async {
    // 云端端点：Anthropic 为内置 Provider，endpoint 默认 https，不做 scheme 强校验
    // （与 AnthropicProvider 行为一致）；仅探测 apiKey 是否已配置。
    if (_config.apiKey.trim().isEmpty) {
      return const LlmEndpointStatus.unavailable(LlmUnavailableReason.noApiKey);
    }
    return const LlmEndpointStatus.available();
  }

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    // 云端端点无需加载，noop（忽略 chatModel 入参，保证覆写签名兼容）。
  }

  @override
  Future<void> releaseResources() async {
    // 与 [CustomRuntime.releaseResources] 对齐：取消在途请求 + 关闭 [Dio]
    // 连接池释放 HTTP keep-alive 套接字。端点切换（云→云换 provider）时由
    // [activeLlmRuntimeProvider] 的 ref.listen 调用，避免连接池泄漏。
    cancel();
    try {
      _dio.close(force: true);
    } catch (e, st) {
      // 关闭失败不阻断端点切换，仅记录。
      // ignore: avoid_print
      print('[AnthropicRuntime] releaseResources 关闭 Dio 失败：$e\n$st');
    }
  }
}
