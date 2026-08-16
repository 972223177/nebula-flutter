// ignore_for_file: prefer_initializing_formals - 私有字段（_registry/_approval/_repo）
// 不能用 `this._x` 作命名参数，须经 initializer 列表赋值（合理用法）。

/// NebulaToolProvider：外部服务工具执行编排（Phase 10，FC-03）。
///
/// 让 LLM 工具调用真正可执行--`executeToolCall` 完成「查服务 -> Approval 三层 ->
/// Router 路由 -> callService 转发 -> outputSchema 校验」编排：
///
/// 1. **查服务**：经 [NebulaServiceRegistry.getService] 按 `svc_<name>` 命中；
///    未命中抛 [UnknownServiceException]。
/// 2. **Approval 拦截**：经 [ApprovalManager.request] 三层审批；[ApprovalRejected]
///    -> abort 该 tool（返回错误 [ToolResult]，**不抛异常**、不调 callService）。
/// 3. **Router 路由**：经 [ExternalQueryRouter.providerFor] 确认存在可用 Provider；
///    无匹配 Provider 时抛 [UnknownServiceException]（future: customDirect 多
///    Provider 选择收敛于此）。
/// 4. **strict callService**：经 [ExternalQueryRepository.callService] 转发，**不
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
import 'package:nebula_flutter/core/services/llm/external/external_query_middleware.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_router.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';

/// 外部服务工具执行器。
final class NebulaToolProvider {
  final NebulaServiceRegistry _registry;
  final ApprovalManager _approval;
  final ExternalQueryRepository _repo;

  /// 可选的外部查询中间件（缓存/限流/超时/取消保护）。
  ///
  /// 非 null 时，`executeToolCall` 经 middleware 的 [query] 方法调用服务
  ///（复用缓存/限流/超时保护），而非直调 [_repo.callService]（裸调无保护）。
  /// 为 null 时回落直调 [_repo.callService]（保持向后兼容）。
  final ExternalQueryMiddleware? _middleware;

  /// 可选的外部查询路由器（按 serviceId 选择 Provider）。
  ///
  /// 非 null 时，`executeToolCall` 经 [ExternalQueryRouter.providerFor] 验证
  /// 存在可用 Provider 后再经 middleware 转发。为 null 时跳过路由验证
  ///（保持向后兼容）。未来引入 customDirect 多 Provider 时，路由逻辑收敛于此。
  final ExternalQueryRouter? _router;

  /// 字符串字段最大长度（消毒用，WR-04）。
  static const int _maxFieldLength = 2048;

  NebulaToolProvider({
    required NebulaServiceRegistry registry,
    required ApprovalManager approval,
    required ExternalQueryRepository repo,
    ExternalQueryMiddleware? middleware,
    ExternalQueryRouter? router,
  }) : _registry = registry,
       _approval = approval,
       _repo = repo,
       _middleware = middleware,
       _router = router;

  /// 执行一次工具调用（四层编排，FC-03）。
  ///
  /// [call] 的 [ToolCall.name] 为 svc id（如 `web_search`）。
  Future<ToolResult> executeToolCall(ToolCall call) async {
    // 1. 查服务（按 svc_<name> 命名空间铁律）
    var service = await _registry.getService('svc_${call.name}');
    if (service == null) {
      // 缓存未命中 → 可能是工具列表缓存过期（服务端发版新增/改名工具）：
      // 主动刷新一次缓存并重查，仍不存在才抛 NOT_FOUND（工具调用失败再提示）。
      // 仅重拉一次，避免无限重试风暴（strict：无缓存时 refresh 上抛 AppException）。
      await _registry.refresh();
      service = await _registry.getService('svc_${call.name}');
    }
    if (service == null) {
      throw UnknownServiceException('svc_${call.name}');
    }

    // 2. Approval 拦截（三层；Rejected -> abort 不抛、不调用）
    final decision = await _approval.request(SkillCall(service, call.arguments));
    if (decision is ApprovalRejected) {
      return ToolResult(name: call.name, output: {'error': '用户拒绝了该操作'});
    }

    // 3. 路由验证：经 Router 确认存在可用 Provider（future: customDirect 多
    //    Provider 选择收敛于此）。无匹配 Provider 时抛 UnknownServiceException。
    if (_router != null) {
      final provider = _router.providerFor(call.name);
      if (provider == null) {
        throw UnknownServiceException('svc_${call.name}');
      }
    }

    // 4. strict callTool（AppException 透传，不 try-catch）
    //    经 middleware 调用（缓存/限流/超时/取消保护），为 null 时直调 repo。
    //    MCP 对齐：repo.callTool 返回 CallToolResult（resultJson/isError），
    //    middleware.query 返回 ExternalQueryResult（formatted 文本）。
    final sanitizedArgs = _sanitizeArguments(call.arguments);
    final String resultJson;
    if (_middleware != null) {
      // 经 middleware 的 query 方法复用缓存/限流/超时保护。
      // middleware 返回 ExternalQueryResult，取 formatted 作为结果文本。
      final result = await _middleware.query(call.name, sanitizedArgs);
      resultJson = result.formatted;
    } else {
      final result = await _repo.callTool(call.name, jsonEncode(sanitizedArgs));
      if (result.isError) {
        throw UnknownServiceException('svc_${call.name}');
      }
      resultJson = result.resultJson;
    }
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
