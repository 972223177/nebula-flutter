/// 路由策略三实现 + PlanParser（AGENT-03）。
///
/// - [IntentMapStrategy]：静态意图→Skill 名映射（弱模型/已知意图快路径）。
/// - [LlmPlannerStrategy]：经 LLM 生成结构化计划（强模型且已规划实现）。
/// - [AdaptiveRoutingStrategy]：运行时按 [LlmRuntime] 能力自适应选上两者。
///
/// D5 降级：Phase 1a [SchemaNode] 无 array 节点、[SchemaParser] 不校验数组，故
/// plan schema 用**扁平 object 固定槽位**（thought + skill1/input1/skill2/input2），
/// [PlanParser] 经 [SchemaParser.parse] 校验顶层后手动读槽位。未知 skill 名直接
/// 忽略、不抛。数组/多步完整支持延后到 Phase 1b schema 扩展。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_input.dart';
import 'package:nebula_flutter/core/services/llm/agent/skill_candidate.dart';

/// 路由策略抽象：将意图解析为有序 [SkillCandidate] 计划。
abstract class RoutingStrategy {
  /// 策略名（便于调试/测试断言）。
  String get name;

  /// 解析 [input] 意图，产出候选计划（空列表 = 未知意图/无计划）。
  Future<List<SkillCandidate>> route(AgentInput input, SkillContext ctx);
}

/// 默认意图→Skill 名映射（初版可扩展）。
///
/// 值均为已注册 Skill 名字符串（非实例；Phase 1a 无 `newInstance()` 工厂）。
/// `echo`/`translate` 指向的 Skill 类已不存在（echo 仅测试用、translate 在
/// v1.4 范围外），映射已删（DEAD 清理）；`web_search`/`weather` 已移除：由
/// Phase 10 ReAct 的 ToolSelector 动态选择 NebulaService（svc_* 命名空间），
/// 不再经 IntentMap 路由。
const Map<String, String> _defaultIntentMap = {
  // 值为已注册 Skill 的 name（非类名）：PolishSkill.name 为小写 'polish'。
  'polish': 'polish',
  'reply': 'ReplySkill',
  'search_history': 'SearchHistorySkill',
  'assistant_chat': 'assistant_chat',
};

/// 静态意图映射策略（快路径）。
///
/// 命中时经 [SkillContext.skills.get] 解析 Skill 实例；未命中（未知意图）返回空
/// 列表，由上层回落或产出空计划（C1：不抛 [UnsupportedError]）。
class IntentMapStrategy implements RoutingStrategy {
  /// 意图→Skill 名映射（默认 [_defaultIntentMap]；构造可注入自定义表）。
  final Map<String, String> _map;

  IntentMapStrategy([Map<String, String>? map]) : _map = map ?? _defaultIntentMap;

  @override
  String get name => 'IntentMap';

  @override
  Future<List<SkillCandidate>> route(AgentInput input, SkillContext ctx) async {
    final name = _map[input.intent];
    if (name == null) return const [];
    final skill = ctx.skills.get(name);
    if (skill == null) return const [];
    return [SkillCandidate(skill, priority: 1.0, args: input.params)];
  }
}

/// LLM 规划策略（强模型且已规划实现）。
///
/// 经 [SkillContext.llm.generate] 产出结构化计划 → [PlanParser.parse] 转为候选列表。
/// 弱模型/未实现规划时不应被选中（由 [AdaptiveRoutingStrategy] 拦截）。
class LlmPlannerStrategy implements RoutingStrategy {
  @override
  String get name => 'LlmPlanner';

  @override
  Future<List<SkillCandidate>> route(AgentInput input, SkillContext ctx) async {
    final skills = ctx.skills.describeAll();
    final messages = [
      const ChatMessage(
        role: 'system',
        content: '你是 Agent Planner。根据意图从可用 Skills 中选出执行步骤，'
            '以结构化 JSON 输出（扁平槽位：thought, skill1, input1, skill2, input2）。',
      ),
      ChatMessage(
        role: 'user',
        content: '意图: ${input.intent}\n'
            '用户原文: ${input.userMessage ?? ""}\n'
            '可选 Skills: ${jsonEncode(skills)}\n'
            '参数: ${jsonEncode(input.params)}',
      ),
    ];

    final buffer = StringBuffer();
    await for (final chunk in ctx.llm.generate(
      messages: messages,
      outputSchema: PlanParser.planSchema,
    )) {
      // T4-CANCEL-DOS：流式推理循环内检查取消，避免已取消仍跑完整个生成。
      // 先中止底层流再抛异常，立即释放推理资源（与 [Executor]/[DefaultAgent]
      // 的取消透传风格一致）。
      if (ctx.cancel.isCanceled) {
        ctx.llm.cancel();
        ctx.cancel.throwIfCanceled();
      }
      buffer.write(chunk);
    }
    return PlanParser.parse(buffer.toString(), ctx.skills);
  }
}

/// 自适应混合策略：先 fast（IntentMap），未命中再 smart（LlmPlanner）。
class AdaptiveRoutingStrategy implements RoutingStrategy {
  final IntentMapStrategy _fast;
  final LlmPlannerStrategy _smart;

  AdaptiveRoutingStrategy(this._fast, this._smart);

  @override
  String get name => 'Adaptive';

  @override
  Future<List<SkillCandidate>> route(AgentInput input, SkillContext ctx) async {
    final fast = await _fast.route(input, ctx);
    if (fast.isNotEmpty) return fast;
    return _smart.route(input, ctx);
  }
}

/// 计划解析（D5 扁平 object 降级）。
///
/// Phase 1a [SchemaNode] 无 array；[PlanParser] 用固定槽位表达「单步或最多 2 步」
/// 计划，经 [SchemaParser.parse] 校验顶层后手动读槽位。未知 skill 名忽略、空计划
/// 返回 [const []]。当前固定 2 槽位（多步支持需升级 SchemaNode 支持 array，
/// 暂无规划）。
class PlanParser {
  /// 扁平 object plan schema（thought + 固定步骤槽位）。
  static const SchemaObject planSchema = SchemaObject(
    properties: {
      'thought': SchemaField(SchemaString(), description: '规划思路', required: false),
      'skill1': SchemaField(SchemaString(), description: '第 1 步 Skill 名', required: false),
      'input1': SchemaField(SchemaString(), description: '第 1 步入参(JSON 字符串)', required: false),
      'skill2': SchemaField(SchemaString(), description: '第 2 步 Skill 名', required: false),
      'input2': SchemaField(SchemaString(), description: '第 2 步入参(JSON 字符串)', required: false),
    },
  );

  /// 解析 LLM 返回的 plan 文本为有序 [SkillCandidate]。
  ///
  /// 顶层经 [SchemaParser.parse] 校验（非法 JSON / 非 Map → 返回空）；未知 skill 名
  /// 直接跳过（不抛，返回有效子集）；空计划 → [const []]。
  static List<SkillCandidate> parse(String response, SkillRegistry registry) {
    final top = SchemaParser.parse(response, planSchema);
    if (top == null) return const [];

    final candidates = <SkillCandidate>[];
    // D5 局限：初版仅支持固定 2 槽位（单步或双步）；数组/多步延后 Phase 1b。
    for (var i = 1; i <= 2; i++) {
      final skillName = top['skill$i'] as String?;
      if (skillName == null || skillName.isEmpty) continue;
      final skill = registry.get(skillName);
      if (skill == null) continue; // 未知 skill 忽略
      final inputRaw = top['input$i'];
      final args = _parseArgs(inputRaw);
      candidates.add(SkillCandidate(
        skill,
        priority: 1.0 - (i - 1) * 0.1,
        rationale: top['thought'] as String?,
        args: args,
      ));
    }
    return candidates;
  }

  /// 将 input 槽位解析为 Map（接受 JSON 字符串或已是 Map）。
  static Map<String, dynamic>? _parseArgs(Object? raw) {
    if (raw == null) return null;
    if (raw is Map<String, dynamic>) return raw;
    if (raw is String) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) return decoded;
      } on FormatException {
        // 非 JSON 字符串：作为单值透传（如纯文本参数）。
        return {'value': raw};
      }
    }
    return null;
  }
}
