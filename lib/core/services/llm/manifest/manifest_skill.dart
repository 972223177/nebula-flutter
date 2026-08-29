/// ManifestSkill：由远程 Skill Manifest 驱动的 [Skill] 实现（Skill 动态化 §5）。
///
/// `implements Skill` 以复用 [ApprovalManager] / Planner / Executor 三层，调用方
/// 零改动。getter 全部由 [SkillManifest] 字段驱动：
/// - [riskLevel] → manifest.riskLevel；[costEstimate] → manifest.costEstimate；
/// - [inputSchema] / [outputSchema] → manifest 的 SchemaNode 树；
/// - [executionMode] → 5 种 mode 分派；[isStreaming] → streamChat；
/// - [involvesLLM] → mode ≠ externalCall（防服务端误标绕过审批闸门）；
/// - [requiresApproval] = riskLevel != low || involvesLLM。
///
/// [execute] 按 [ExecutionMode] 分派：
/// - `singleLlm`：promptTemplate 填充 → llm.generate → SchemaParser 解析；
/// - `singleLlmWithFilter`：+ 输出过滤（[OutputFilterPort]）+ 长度钳制；
/// - `streamChat`：逐 chunk 流式 yield；
/// - `externalCall`：委托注入的外部服务执行；
/// - `reactLoop`：委托注入的 ReAct 循环（保留代码，不重写）。
///
/// 本文件为纯 Dart，**不 import package:flutter**（core 单向依赖铁律：
/// core 不反向依赖 feature；外部服务与 ReAct 经端口注入）。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_react_loop_port.dart';
import 'package:nebula_flutter/core/services/llm/manifest/output_filter_port.dart';
import 'package:nebula_flutter/core/services/llm/manifest/skill_manifest.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show ChatMessage, llmMaxTokens;
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';

/// 由 [SkillManifest] 驱动的动态 [Skill]。
final class ManifestSkill implements Skill {
  /// manifest（数据模型）。
  final SkillManifest manifest;

  /// 输出过滤端口（singleLlmWithFilter 用；core 侧抽象，feature 实现注入）。
  final OutputFilterPort? outputFilter;

  /// 外部服务执行端口（externalCall 用；复用 [ExternalServiceGateway]）。
  final ExternalServiceGateway? externalGateway;

  /// ReAct 循环端口（reactLoop 用）。
  final ManifestReactLoopPort? reactLoop;

  ManifestSkill({
    required this.manifest,
    this.outputFilter,
    this.externalGateway,
    this.reactLoop,
  });

  @override
  String get name => manifest.id;

  @override
  String get id => manifest.id;

  @override
  String get version => manifest.version;

  @override
  String get description => manifest.description;

  @override
  SkillRiskLevel get riskLevel => manifest.riskLevel;

  @override
  SkillCostEstimate get costEstimate => manifest.costEstimate;

  @override
  bool get isStreaming => manifest.isStreaming;

  @override
  bool get involvesLLM => manifest.executionMode.involvesLLM;

  @override
  bool get requiresApproval =>
      riskLevel != SkillRiskLevel.low || involvesLLM;

  @override
  List<String> get dependencies => const [];

  @override
  SchemaSchema get inputSchema => manifest.inputSchema;

  @override
  SchemaSchema get outputSchema => manifest.outputSchema;

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) {
    switch (manifest.executionMode) {
      case ExecutionMode.singleLlm:
        return _executeSingleLlm(input, ctx);
      case ExecutionMode.singleLlmWithFilter:
        return _executeSingleLlmWithFilter(input, ctx);
      case ExecutionMode.streamChat:
        // 流式由 executeStream 处理；execute 聚合为单结果。
        return _executeStreamAggregated(input, ctx);
      case ExecutionMode.externalCall:
        return _executeExternalCall(input, ctx);
      case ExecutionMode.reactLoop:
        return _executeReactLoop(input, ctx);
    }
  }

  /// 流式分派：仅 streamChat 覆盖（逐 chunk yield）；其余等价基类默认
  /// （execute → 单 DoneEvent）。
  @override
  Stream<SkillEvent> executeStream(SkillInput input, SkillContext ctx) async* {
    if (manifest.executionMode != ExecutionMode.streamChat) {
      yield SkillDoneEvent(await execute(input, ctx));
      return;
    }
    await ctx.ensureReady();
    final prompt = _renderPrompt(input);
    final buffer = StringBuffer();
    await for (final chunk in ctx.llm.generate(
      messages: [ChatMessage(role: 'user', content: prompt)],
      // manifest 显式配置则尊重；未配置时按 runtime 分层（本地 256 / 云端
      // 1024）——云端推理模型思考链吃 token，256 会被截断（2026-08-29 修复）。
      maxTokens: manifest.maxTokens ?? llmMaxTokens(ctx.llm),
      temp: manifest.temp ?? 0.7,
    )) {
      ctx.cancel.throwIfCanceled();
      buffer.write(chunk);
      yield SkillTokenEvent(chunk);
    }
    yield SkillDoneEvent(SkillSuccess({'text': buffer.toString()}));
  }

  /// streamChat 的 execute 聚合：消费 executeStream 取末尾 DoneEvent。
  Future<SkillResult> _executeStreamAggregated(
    SkillInput input,
    SkillContext ctx,
  ) async {
    SkillResult? result;
    await for (final event in executeStream(input, ctx)) {
      if (event is SkillDoneEvent) result = event.result;
    }
    return result ?? const SkillFailure('executeStream 未产出结果');
  }

  /// singleLlm：prompt 填充 → llm.generate → SchemaParser 解析。
  Future<SkillResult> _executeSingleLlm(SkillInput input, SkillContext ctx) async {
    try {
      await ctx.ensureReady();
    } on StateError {
      return const SkillFailure('未配置 chat 模型');
    }
    final prompt = _renderPrompt(input);
    final buffer = StringBuffer();
    await for (final chunk in ctx.llm.generate(
      messages: [ChatMessage(role: 'user', content: prompt)],
      outputSchema: manifest.outputSchema,
      // manifest 显式配置则尊重；未配置时按 runtime 分层（本地 128 / 云端
      // 1024）——云端推理模型思考链吃 token，128 致 content 空 → 输出格式
      // 无法识别（2026-08-29 修复）。
      maxTokens: manifest.maxTokens ?? llmMaxTokens(ctx.llm, local: 128),
      temp: manifest.temp ?? 0.3,
    )) {
      ctx.cancel.throwIfCanceled();
      buffer.write(chunk);
    }
    final parsed = SchemaParser.parse(buffer.toString(), manifest.outputSchema);
    if (parsed == null) {
      return const SkillFailure('输出格式无法识别');
    }
    return SkillSuccess(parsed);
  }

  /// singleLlmWithFilter：singleLlm + 输出过滤 + 长度钳制。
  Future<SkillResult> _executeSingleLlmWithFilter(
    SkillInput input,
    SkillContext ctx,
  ) async {
    final result = await _executeSingleLlm(input, ctx);
    if (result is! SkillSuccess) return result;
    final filter = outputFilter;
    if (filter == null) return result;
    final maxLength = manifest.filterConfig?.maxLength ?? 200;
    final text = result.value['text'];
    if (text is String) {
      final filtered = await filter.filter(text);
      result.value['text'] = filter.enforceLength(filtered, maxChars: maxLength);
    }
    return result;
  }

  /// externalCall：委托注入的外部服务执行。
  Future<SkillResult> _executeExternalCall(
    SkillInput input,
    SkillContext ctx,
  ) async {
    final gateway = externalGateway;
    final serviceId = manifest.serviceId;
    if (gateway == null || serviceId == null) {
      return const SkillFailure('externalCall 未装配外部服务');
    }
    final paramsJson = _encodeParams(input.raw);
    final result = await gateway.callTool(serviceId, paramsJson);
    if (result.isError) {
      return SkillFailure(result.resultJson);
    }
    try {
      final decoded = jsonDecode(result.resultJson);
      if (decoded is Map) {
        return SkillSuccess(Map<String, dynamic>.from(decoded));
      }
      return SkillSuccess({'result': decoded});
    } catch (_) {
      return SkillSuccess({'raw': result.resultJson});
    }
  }

  /// reactLoop：委托注入的 ReAct 循环（保留代码，不重写）。
  Future<SkillResult> _executeReactLoop(SkillInput input, SkillContext ctx) async {
    final port = reactLoop;
    if (port == null) {
      return const SkillFailure('reactLoop 未装配');
    }
    final buffer = StringBuffer();
    await for (final chunk in port.processMessageStream(
      sessionId: input.getStringOrNull('sessionId'),
      personaId: input.getStringOrNull('personaId'),
      query: input.getStringOrNull('query') ?? '',
      cancelToken: ctx.cancel,
    )) {
      ctx.cancel.throwIfCanceled();
      buffer.write(chunk);
    }
    return SkillSuccess({'text': buffer.toString()});
  }

  /// 渲染 prompt：{{var}} 占位替换 + style_instruction 风格映射。
  String _renderPrompt(SkillInput input) {
    var template = manifest.promptTemplate;
    // 风格映射：style 参数 → 指令短语
    final style = input.getStringOrNull('style');
    final styleInstruction = manifest.styleMapping[style] ??
        manifest.styleMapping['natural'] ??
        '自然流畅、口语化';
    template = template.replaceAll('{{style_instruction}}', styleInstruction);
    // 通用 {{key}} 替换
    for (final e in input.raw.entries) {
      template = template.replaceAll('{{${e.key}}}', e.value.toString());
    }
    return template;
  }

  static String _encodeParams(Map<String, dynamic> raw) {
    final buf = StringBuffer();
    buf.write('{');
    var first = true;
    for (final e in raw.entries) {
      if (!first) buf.write(',');
      first = false;
      buf.write(jsonEncode(e.key));
      buf.write(':');
      buf.write(jsonEncode(e.value));
    }
    buf.write('}');
    return buf.toString();
  }
}
