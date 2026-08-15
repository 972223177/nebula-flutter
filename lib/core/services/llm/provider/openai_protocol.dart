/// OpenAI-compatible HTTP 协议共享逻辑（CLOUD-02/04）。
///
/// 供 [CustomEndpointProvider] 复用 `testConnection` / `listModels` 的 HTTP 实现，
/// 以及 [extractOpenAiText] 响应解析（OpenAiProvider 已删，其 chat/completions
/// 形态由 [CustomEndpointProvider] 覆盖），避免重复（规范：重复 ≥3 次抽到 core）。
/// 统一使用 **dio**（已在 pubspec.yaml 声明），禁止引入 `http` 包。
///
/// 本文件为纯 Dart，**不 import package:flutter**，**不引 AgentTracer**
/// （D1 安全红线：避免泄露 API Key）。
library;

import 'package:dio/dio.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';

/// 校验端点是否为 HTTPS（AR-1 安全红线）。
///
/// Custom 端点默认仅允许 `https`（含本地回环 `http://localhost` /
/// `http://127.0.0.1` 例外，便于本地 vLLM 调试）。返回 null 表示合法；
/// 否则返回面向用户的错误提示。
String? validateEndpointScheme(String endpoint) {
  final uri = Uri.tryParse(endpoint);
  if (uri == null) return '端点 URL 无法解析';
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  if (scheme == 'https') return null;
  // 允许本地回环（调试用），其余 http 一律阻止。
  if (scheme == 'http' &&
      (host == 'localhost' || host == '127.0.0.1' || host == '::1')) {
    return null;
  }
  return '出于安全考虑，自定义端点仅支持 HTTPS（本机调试可用 http://localhost）';
}

/// 测试连接的超时阈值。
///
/// 调大到 10s（2026-08-15）：1s 对公网 LLM API 过短——DeepSeek 等端点的首次
/// 响应（TLS 握手 + 鉴权 + 真实模型推理）TTFB 常达 1~3s，1s 必然超时，导致
/// 测试连接误报「连接超时」，而 AI 助手用正常超时却能正常生成（同 endpoint/
/// model/key）。测试连接是用户手动触发，等待 10s 可接受；此值同时作用于
/// OpenAI/Anthropic 协议的 connect/send/receive 超时与整体 `.timeout()`。
const Duration kTestConnectionTimeout = Duration(seconds: 10);

/// 用 OpenAI-compatible 协议测试连接：发最小 hello，≤超时阈值返回成功/失败。
///
/// [endpoint] 为 provider 根端点（如 `https://api.openai.com/v1`），
/// [apiKey] 放 `Authorization: Bearer` 头（不拼 URL，防泄露），
/// [modelName] 用于 chat completion 的 `model` 字段。
Future<TestResult> openAiTestConnection({
  required String endpoint,
  required String apiKey,
  required String modelName,
  Dio? dio,
}) async {
  final stopwatch = Stopwatch()..start();
  final client = dio ?? Dio();
  try {
    // WR-03：connect/receive 为分阶段超时，叠加 `.timeout()` 保证整体 ≤1s。
    final request = client.post<Map<String, dynamic>>(
      '$endpoint/chat/completions',
      data: {
        'model': modelName.isNotEmpty ? modelName : 'gpt-3.5-turbo',
        'messages': [
          {'role': 'system', 'content': 'ping'},
        ],
        'max_tokens': 1,
      },
      options: Options(
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
        },
        sendTimeout: kTestConnectionTimeout,
        connectTimeout: kTestConnectionTimeout,
        receiveTimeout: kTestConnectionTimeout,
      ),
    );
    await request.timeout(kTestConnectionTimeout);
    stopwatch.stop();
    return TestResult(ok: true, latency: stopwatch.elapsed);
  } on DioException catch (e) {
    stopwatch.stop();
    return TestResult(
      ok: false,
      latency: stopwatch.elapsed,
      error: e.message ?? 'connection failed',
    );
  } catch (e) {
    stopwatch.stop();
    return TestResult(ok: false, latency: stopwatch.elapsed, error: '$e');
  }
}

/// 用 OpenAI-compatible 协议拉取模型列表。
Future<List<CloudModelInfo>> openAiListModels({
  required String endpoint,
  required String apiKey,
  Dio? dio,
}) async {
  final client = dio ?? Dio();
  try {
    final response = await client.get<Map<String, dynamic>>(
      '$endpoint/models',
      options: Options(
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
        },
        connectTimeout: kTestConnectionTimeout,
        receiveTimeout: kTestConnectionTimeout,
      ),
    );
    final data = response.data;
    if (data == null) return const [];
    final list = data['data'] as List<dynamic>? ?? const [];
    final out = <CloudModelInfo>[];
    for (final item in list) {
      if (item is Map<String, dynamic>) {
        final id = item['id'];
        if (id is String) {
          out.add(CloudModelInfo(id: id, label: id));
        }
      }
    }
    return out;
  } on DioException {
    return const [];
  } catch (_) {
    return const [];
  }
}

/// 解析 OpenAI chat completion 响应文本（供 [CustomRuntime] 复用）。
///
/// 从 `openai_runtime.dart` 迁移而来（OpenAiRuntime 删除后，此纯解析函数作为
/// OpenAI-compatible 共享逻辑归入本协议文件）。对 `choices[].message.content`
/// 取首个非空文本；结构不符返回 null。
String? extractOpenAiText(Object? data) {
  final message = extractOpenAiMessage(data);
  if (message == null) return null;
  final text = message['content'];
  return text is String ? text : null;
}

/// 取 OpenAI chat completion 响应中 `choices[0].message`（含 content / tool_calls）。
///
/// Phase 10 原生 fc（10-B）：模型在注入 tools 后可能返回 `message.tool_calls`
/// （原生工具调用），而旧 [extractOpenAiText] 只取 content 会**丢弃 tool_calls**。
/// 此函数返回完整 message，由 [CustomRuntime] 决定 yield tool_calls（文本承载
/// 结构化）还是 content。结构不符返回 null。
Map<String, dynamic>? extractOpenAiMessage(Object? data) {
  if (data is! Map<String, dynamic>) return null;
  final choices = data['choices'] as List<dynamic>? ?? const [];
  for (final choice in choices) {
    if (choice is Map<String, dynamic>) {
      final message = choice['message'];
      if (message is Map<String, dynamic>) return message;
    }
  }
  return null;
}
