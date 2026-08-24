import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';

/// 外部服务（MCP 对齐：工具发现与通用调用）Repository。
///
/// 所有对外部 API 的调用均通过服务端 gRPC 代理，客户端不持有 API Key，
/// 配额管理也由服务端统一处理。响应错误码映射：
/// - 1600 QUOTA_EXCEEDED：免费配额已用完
/// - 1601 SERVICE_UNAVAILABLE：服务暂时不可用
/// - 1602 INVALID_CITY：城市不存在
/// - 1004 RATE_LIMITED：请求过于频繁
///
/// **MCP 对齐（2026-08-11）**：后端已从旧 `external/list_services` +
/// `external/call_service` + `ServiceDescriptor` 迁移到 MCP 对齐的
/// `external/tools/list` + `external/tools/call` + `Tool`。weather / web_search /
/// geo_ip 已归入 tools/list 统一暴露，独立 `query_weather` / `web_search` method
/// 已删。本类收敛到 [listTools] / [callTool] 两个入口（决策1：删其余入口）。
///
/// 工具发现（listTools）与通用调用（callTool）为 LLM Agent Function Calling 支撑，
/// 异常透传（不 try-catch），由调用方（agent）处理 [AppException]：
/// - 未知 name → NOT_FOUND(1003)
/// - arguments 非法（非 JSON / 非对象 / 缺必填 / 类型不符）→ INVALID_PARAM(1000)
/// 外部工具网关抽象（可测性接缝）。
///
/// 与 [LlmModelController] 同模式：具体 [ExternalQueryRepository] 实现本接口，
/// 上层（[AssistantService]）只依赖抽象，测试可用 Fake 返回可控结果而无需
/// 构造 GrpcCodec / 发起真实请求。
abstract class ExternalServiceGateway {
  /// 工具发现：拉取当前可用外部工具清单（LLM Agent 工具目录，MCP tools/list）。
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  });

  /// 通用工具调用（MCP tools/call），按 [name] 路由执行并返回结构化结果。
  Future<CallToolResult> callTool(String name, String arguments);

  /// Skill Manifest 清单拉取（external/skills/list），返回条目列表 + skills_version_hash。
  Future<ListSkillManifestsResult> listSkills({List<String>? ids});
}

/// 外部查询 Repository（MCP 对齐：listTools / callTool）。
///
/// **迁移自** `lib/features/ai_assistant/data/services/external_service_repository.dart`
/// 及旧 `external/list_services`+`external/call_service` 协议。2026-08-11 收敛：
/// 删除 legacy [queryWeather] / [webSearch]（后端独立 method 已删，统一走
/// [callTool]），抽象收敛为 [listTools] / [callTool]（决策1）。
class ExternalQueryRepository implements ExternalServiceGateway {
  final GrpcCodec _codec;

  ExternalQueryRepository(this._codec);

  /// 工具发现：拉取当前可用外部工具清单（MCP tools/list）。
  ///
  /// 返回 [ListToolsResult]，含 [Tool] 列表、客户端缓存建议 TTL（秒）、
  /// 完整内容哈希（任一字段变化即变，客户端据此判断是否重拉）。
  ///
  /// [category] 按分类过滤（空表示不过滤）；[onlyAvailable] 仅返回可用工具；
  /// [names] 按 name 精确拉取（空表示全部）；[searchKeyword] 按
  /// name/description 模糊过滤（空表示不过滤）。
  ///
  /// 失败抛 [AppException]，由调用方处理（如重试 / 提示）。
  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) {
    final req = ListToolsRequest(
      category: category,
      onlyAvailable: onlyAvailable,
      names: names,
      searchKeyword: searchKeyword,
    );
    return _codec.sendRequest<ListToolsRequest, ListToolsResult>(
      method: ApiMethods.externalListTools,
      request: req,
      fromBuffer: ListToolsResult.fromBuffer,
    );
  }

  /// 调用指定外部工具（通用 Agent 工具执行入口，MCP tools/call）。
  ///
  /// [name] 为目标工具名（等于 [Tool.name），[arguments] 须为符合该工具
  /// input_schema 的 JSON 对象字符串。返回 [CallToolResult]，含 result_json /
  /// param_issues / is_error / content（语义对齐 MCP CallToolResult）。
  ///
  /// 失败抛 [AppException]：未知 name → NOT_FOUND(1003)；arguments 非法 →
  /// INVALID_PARAM(1000)；上游配额/不可用/限流 → 复用 SERVICE_UNAVAILABLE /
  /// QUOTA_EXCEEDED / RATE_LIMITED。
  @override
  Future<CallToolResult> callTool(String name, String arguments) {
    final req = CallToolRequest(name: name, arguments: arguments);
    return _codec.sendRequest<CallToolRequest, CallToolResult>(
      method: ApiMethods.externalCallTool,
      request: req,
      fromBuffer: CallToolResult.fromBuffer,
    );
  }

  /// Skill Manifest 清单拉取（external/skills/list）。
  ///
  /// [ids] 按 id 过滤（空 = 全部）。返回 [ListSkillManifestsResult]，含条目列表
  /// 与 [skills_version_hash]（客户端据此判断缓存是否需刷新）。
  ///
  /// 失败抛 [AppException]，由调用方（[ManifestSkillRegistry]）处理。
  @override
  Future<ListSkillManifestsResult> listSkills({List<String>? ids}) {
    final req = ListSkillManifestsRequest(
      ids: ids ?? const [],
    );
    return _codec.sendRequest<ListSkillManifestsRequest, ListSkillManifestsResult>(
      method: ApiMethods.externalSkillsList,
      request: req,
      fromBuffer: ListSkillManifestsResult.fromBuffer,
    );
  }
}

/// 外部工具仓库 Provider（依赖 [grpcCodecProvider]）。
///
/// [AIAssistantNotifier] 经此获取 [ExternalServiceGateway] 注入 [AssistantService]，
/// 用于 AI 助手的工具调用（MCP tools/list + tools/call）。测试可 override 为
/// Fake 实现，避免构造 [GrpcCodec] / 发起真实请求。
final externalServiceRepositoryProvider = Provider<ExternalServiceGateway>(
  (ref) => ExternalQueryRepository(ref.watch(grpcCodecProvider)),
);
