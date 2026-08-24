/// Skill Manifest 数据模型（Skill 动态化 §4.1 / §4.3）。
///
/// 表示一份远程下发的 Skill 编排契约：元数据 + prompt + schema + 执行模式。
/// 由 [SkillManifest.fromJson] 从后端下发的 `manifest_json` JSON 反序列化。
///
/// 纯 Dart（core），不依赖 feature 层，符合 core 单向依赖铁律。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/manifest/schema_node_codec.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// Skill 执行模式（前端 §3.1，5 种内置编排，枚举白名单防远程表达任意逻辑）。
enum ExecutionMode {
  /// 单次 LLM 生成 → SchemaParser 解析 → yield。
  singleLlm,

  /// singleLlm + OutputFilter 过滤 + 长度钳制。
  singleLlmWithFilter,

  /// 流式生成，逐 chunk yield。
  streamChat,

  /// 复用现有外部服务执行（NebulaService 先例）。
  externalCall,

  /// 委托现有 ReAct 循环（保留代码，不重写）。
  reactLoop;

  /// 按执行模式推导是否触发 LLM 推理（服务端无字段，防误标绕过审批闸门）。
  bool get involvesLLM => this != ExecutionMode.externalCall;
}

/// Manifest JSON 反序列化异常（格式非法 / 方言不符 / 超限）。
class ManifestParseException implements Exception {
  final String message;
  const ManifestParseException(this.message);

  @override
  String toString() => 'ManifestParseException: $message';
}

/// Skill Manifest（客户端数据模型）。
///
/// 字段语义与后端 `skill_manifest.proto` 的 `manifest_json` 对齐（后端 §2.1）。
class SkillManifest {
  /// manifest id（如 `polish`）。
  final String id;

  /// 语义化版本（如 `1.2.0`）。
  final String version;

  /// 一句话能力描述。
  final String description;

  /// 风险等级。
  final SkillRiskLevel riskLevel;

  /// 成本估算。
  final SkillCostEstimate costEstimate;

  /// 是否流式输出。
  final bool isStreaming;

  /// 执行模式（5 种之一）。
  final ExecutionMode executionMode;

  /// 输入 Schema（已反序列化为 SchemaNode 树）。
  final SchemaSchema inputSchema;

  /// 输出 Schema（已反序列化为 SchemaNode 树）。
  final SchemaSchema outputSchema;

  /// prompt 模板（singleLlm* / streamChat 用），`{{var}}` 占位。
  final String promptTemplate;

  /// 风格映射（PolishSkill 的风格映射，singleLlm* 用）。
  final Map<String, String> styleMapping;

  /// 过滤配置（singleLlmWithFilter 用）。
  final FilterConfig? filterConfig;

  /// 最大输出 token（singleLlm / streamChat 用）。
  final int? maxTokens;

  /// 采样温度。
  final double? temp;

  /// 外部服务 id（externalCall 用；NebulaService 已实现，无需迁移）。
  final String? serviceId;

  const SkillManifest({
    required this.id,
    required this.version,
    required this.description,
    required this.riskLevel,
    required this.costEstimate,
    required this.isStreaming,
    required this.executionMode,
    required this.inputSchema,
    required this.outputSchema,
    this.promptTemplate = '',
    this.styleMapping = const {},
    this.filterConfig,
    this.maxTokens,
    this.temp,
    this.serviceId,
  });

  /// 从后端下发的 `manifest_json` JSON 反序列化。
  ///
  /// 任一字面/方言非法（未知 executionMode / riskLevel / schema 方言 /
  /// 必填缺失）抛 [ManifestParseException]，由 [ManifestSecurity.validate]
  /// 捕获并拒绝加载该 manifest。
  factory SkillManifest.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final version = json['version'] as String?;
    if (id == null || id.isEmpty) {
      throw const ManifestParseException('manifest 缺 id');
    }
    if (version == null || version.isEmpty) {
      throw const ManifestParseException('manifest 缺 version');
    }

    final modeStr = json['executionMode'] as String?;
    ExecutionMode? mode;
    for (final m in ExecutionMode.values) {
      if (m.name == modeStr) {
        mode = m;
        break;
      }
    }
    if (mode == null) {
      throw ManifestParseException('未知 executionMode: $modeStr');
    }

    final riskStr = json['riskLevel'] as String?;
    final risk = switch (riskStr) {
      'low' => SkillRiskLevel.low,
      'medium' => SkillRiskLevel.medium,
      'high' => SkillRiskLevel.high,
      _ => throw ManifestParseException('未知 riskLevel: $riskStr'),
    };

    final desc = (json['description'] as String?) ?? '';
    final isStreaming = (json['isStreaming'] as bool?) ?? (mode == ExecutionMode.streamChat);

    // costEstimate 解析（缺省为零成本）
    final cost = _parseCostEstimate(json['costEstimate']);

    // input/output schema（顶层必须为 object，方言不符抛错）
    final inputSchema = SchemaNodeCodec.parseSchema(json['inputSchema']);
    final outputSchema = SchemaNodeCodec.parseSchema(json['outputSchema']);

    final promptTemplate = (json['promptTemplate'] as String?) ?? '';
    final styleMapping = <String, String>{};
    if (json['styleMapping'] is Map) {
      (json['styleMapping'] as Map).forEach((k, v) {
        if (k is String && v is String) styleMapping[k] = v;
      });
    }

    FilterConfig? filterConfig;
    final fc = json['filterConfig'];
    if (fc is Map) {
      filterConfig = FilterConfig(
        enabled: (fc['enabled'] as bool?) ?? true,
        maxLength: (fc['maxLength'] as num?)?.toInt(),
      );
    }

    final maxTokens = (json['maxTokens'] as num?)?.toInt();
    final temp = (json['temp'] as num?)?.toDouble();
    final serviceId = json['serviceId'] as String?;

    return SkillManifest(
      id: id,
      version: version,
      description: desc,
      riskLevel: risk,
      costEstimate: cost,
      isStreaming: isStreaming,
      executionMode: mode,
      inputSchema: inputSchema,
      outputSchema: outputSchema,
      promptTemplate: promptTemplate,
      styleMapping: styleMapping,
      filterConfig: filterConfig,
      maxTokens: maxTokens,
      temp: temp,
      serviceId: serviceId,
    );
  }

  static SkillCostEstimate _parseCostEstimate(Object? json) {
    if (json is! Map) return SkillCostEstimate.zero;
    final tokens = (json['tokens'] as num?)?.toInt() ?? 0;
    final level = switch (json['level'] as String?) {
      'trivial' => SkillCostLevel.trivial,
      'light' => SkillCostLevel.light,
      'moderate' => SkillCostLevel.moderate,
      'heavy' => SkillCostLevel.heavy,
      _ => SkillCostLevel.trivial,
    };
    final seconds = (json['duration'] as String?)?.let(_parseDurationSec);
    return SkillCostEstimate(
      tokens: tokens,
      duration: Duration(seconds: seconds ?? 0),
      level: level,
    );
  }

  static int? _parseDurationSec(String raw) {
    // 支持 "2s" / "3s" 形式；其余格式忽略。
    if (raw.endsWith('s')) {
      return int.tryParse(raw.substring(0, raw.length - 1));
    }
    return null;
  }
}

/// 过滤配置（singleLlmWithFilter 用）。
class FilterConfig {
  final bool enabled;
  final int? maxLength;

  const FilterConfig({this.enabled = true, this.maxLength});
}

/// 让对象方法可用（`let` 语义，避免额外依赖）。
extension _ObjectHelper<T> on T {
  R? let<R>(R Function(T) f) => f(this);
}
