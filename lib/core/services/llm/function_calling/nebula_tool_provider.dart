// ignore_for_file: prefer_initializing_formals - 私有字段（_registry/_approval/_repo）
// 不能用 `this._x` 作命名参数，须经 initializer 列表赋值（合理用法）。

/// NebulaToolProvider：外部服务工具执行编排（Phase 10，FC-03）。
///
/// 让 LLM 工具调用真正可执行——`executeToolCall` 完成「查服务 → Approval 三层 →
/// callService 转发 → outputSchema 校验」编排：
///
/// 1. **查服务**：经 [NebulaServiceRegistry.getService] 按 `svc_<name>` 命中；
///    未命中抛 [UnknownServiceException]。
/// 2. **Approval 拦截**：经 [ApprovalManager.request] 三层审批；[ApprovalRejected]
///    → abort 该 tool（返回错误 [ToolResult]，**不抛异常**、不调 callService）。
/// 3. **strict callService**：经 [ExternalQueryRepository.callService] 转发，**不
///    try-catch**（[AppException] 原样上抛，错误传播铁律）；成功解析 result_json
///    经 [SchemaParser.parse] 按 outputSchema 校验，失败返回带 error 的 [ToolResult]
///    （单 tool 失败隔离）。
///
/// 安全：工具参数在转发前消毒（复用 Phase 9 WR-04 模式：去控制字符 + 完整码点
/// 截断），防注入控制序列污染服务端（T-10-04 / Guardrail「工具输入消毒」）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_definition.dart';

/// 外部服务工具执行器。
final class NebulaToolProvider {
  final NebulaServiceRegistry _registry;
  final ApprovalManager _approval;
  final ExternalQueryRepository _repo;

  /// 字符串字段最大长度（消毒用，WR-04）。
  static const int _maxFieldLength = 2048;

  NebulaToolProvider({
    required NebulaServiceRegistry registry,
    required ApprovalManager approval,
    required ExternalQueryRepository repo,
  }) : _registry = registry,
       _approval = approval,
       _repo = repo;

  /// 执行一次工具调用（三层编排，FC-03）。
  ///
  /// [call] 的 [ToolCall.name] 为 svc id（如 `web_search`）。
  Future<ToolResult> executeToolCall(ToolCall call) async {
    // 1. 查服务（按 svc_<name> 命名空间铁律）
    final service = await _registry.getService('svc_${call.name}');
    if (service == null) {
      throw UnknownServiceException('svc_${call.name}');
    }

    // 2. Approval 拦截（三层；Rejected → abort 不抛、不调用）
    final decision = await _approval.request(SkillCall(service, call.arguments));
    if (decision is ApprovalRejected) {
      return ToolResult(name: call.name, output: {'error': '用户拒绝了该操作'});
    }

    // 3. strict callService（AppException 透传，不 try-catch）
    final sanitizedArgs = _sanitizeArguments(call.arguments);
    final resultJson = await _repo.callService(call.name, jsonEncode(sanitizedArgs));
    dynamic decoded;
    try {
      decoded = jsonDecode(resultJson);
    } catch (_) {
      decoded = {'raw': resultJson};
    }

    // outputSchema 校验（单 tool 失败隔离：校验失败返回 error，不中断其它工具）
    if (decoded is Map) {
      final normalized = Map<String, dynamic>.from(decoded);
      final validated = SchemaParser.parse(
        jsonEncode(normalized),
        service.outputSchema,
      );
      if (validated != null) {
        // CR-03：返回前统一消毒工具输出（第三方内容），防注入 LLM context
        return ToolResult(name: call.name, output: _sanitizeValue(validated));
      }
      return ToolResult(name: call.name, output: {'error': '工具输出不符合 schema'});
    }
    // CR-03：non-Map 分支同样消毒（T-10-04 注入链路闭合）
    return ToolResult(name: call.name, output: _sanitizeValue(decoded));
  }

  /// 消毒工具参数：对字符串字段去控制字符 + 完整码点截断（WR-04）。
  ///
  /// 防 LLM 生成参数注入控制序列 / 超长污染服务端。递归处理嵌套 map/list。
  static Map<String, dynamic> _sanitizeArguments(Map<String, dynamic> args) {
    final out = <String, dynamic>{};
    args.forEach((k, v) {
      out[k] = _sanitizeValue(v);
    });
    return out;
  }

  static Object? _sanitizeValue(Object? value) {
    if (value is String) {
      final noControl = value.replaceAll(
        RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'),
        '',
      );
      final trimmed = noControl.trim();
      return _truncateCodepoints(trimmed, _maxFieldLength);
    }
    if (value is Map) {
      final out = <String, dynamic>{};
      value.forEach((k, v) => out[k.toString()] = _sanitizeValue(v));
      return out;
    }
    if (value is List) {
      return value.map(_sanitizeValue).toList();
    }
    return value;
  }

  /// 按完整码点截断（避免切分 surrogate pair 产生悬挂高位代理）。
  static String _truncateCodepoints(String input, int maxLength) {
    if (input.length <= maxLength) return input;
    return String.fromCharCodes(input.runes.take(maxLength).toList());
  }
}
