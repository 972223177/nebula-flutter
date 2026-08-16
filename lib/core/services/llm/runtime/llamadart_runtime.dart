import 'dart:async';

import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_to_grammar.dart';
import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';

/// 本地 LLM 运行时（RUNTIME-01 实现）。
///
/// 持有 [InferenceChannel]（抽象，测试可注入 [FakeInferenceChannel]）。
/// 生成时将 [outputSchema]（[SchemaNode]）经 [SchemaToGrammar.toGBNF] 转为
/// GBNF 受控解码串，注入 `channel.streamChat(..., grammar:)`——从采样层强制
/// 模型只产出可解析结构，根治弱模型吐符号乱码（替代逐 token 正则）。转出的
/// GBNF 为空（如未支持的节点）则不加 grammar，退化为非约束流（由上层
/// [SchemaParser] 兜底）。弱模型 [supportsPlanning] 恒 false。
///
/// 本文件为纯 Dart（仅依赖 llamadart 的类型与抽象通道），**不 import
/// package:flutter**。
class LlamadartRuntime extends LlmRuntime {
  final InferenceChannel _channel;

  /// 内部订阅（cancel 时取消），避免孤立流在超时后抛未捕获异常。
  StreamSubscription<String>? _sub;

  /// 当前返回的 [StreamController]（cancel 时关闭，通知消费者流结束）。
  StreamController<String>? _controller;

  /// 本地资源管理者（[ModelManager] 包装）。[releaseResources] 委托其引用计数
  /// 释放原生引擎；为 null 时退化为 noop（测试 Fake Channel 或无需释放的场景）。
  final LocalLlmResourceManager? _resourceManager;

  /// 注入推理通道（默认真实 [LlmEngineChannel]，测试注入 Fake）。
  /// [resourceManager] 可选：传入后 [releaseResources] 会释放本地引擎权重。
  LlamadartRuntime(
    this._channel, {
    this._resourceManager,
  });

  /// 生成流式输出（非重入：连续两次调用会覆盖 [_sub]，前一次订阅泄漏且无法
  /// 被 [cancel] 取消）。当前由 [ModelManager] 单推理队列串行化；若作为独立运行时
  /// 直接使用，调用方须自行保证串行。
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    // 将本地轻量 ChatMessage 映射为 llamadart 的 LlamaChatMessage。
    final history = messages
        .map(
          (m) =>
              LlamaChatMessage.fromText(role: _role(m.role), text: m.content),
        )
        .toList(growable: false);

    // outputSchema → GBNF 受控解码串；空串表示无约束（交由 SchemaParser 兜底）。
    // 后续 Phase 1b 接入 llama.cpp 原生 GBNF 约束解码后，此处可移除 toGBNF 降级
    // 分支，直接保证所有受支持 Schema 均产出非空 grammar（收口点明确）。
    final rawGrammar = outputSchema == null
        ? null
        : SchemaToGrammar.toGBNF(outputSchema);
    final effectiveGrammar = (rawGrammar == null || rawGrammar.isEmpty)
        ? null
        : rawGrammar;

    final controller = StreamController<String>();
    _controller = controller;
    // 用 StreamController 包裹底层流，以支持外部 cancel 取消订阅（避免孤立流
    // 在 30s 超时抛未捕获异常），同时隔绝 cancel 与底层 cancelChat 语义差异。
    _sub = _channel
        .streamChat(
          history,
          maxTokens: maxTokens,
          temp: temp,
          penalty: penalty,
          grammar: effectiveGrammar,
        )
        .listen(
          (chunk) {
            if (!controller.isClosed) controller.add(chunk);
          },
          onError: (e, st) {
            if (!controller.isClosed) controller.addError(e, st);
          },
          onDone: () {
            if (!controller.isClosed) controller.close();
          },
        );
    return controller.stream;
  }

  @override
  void cancel() {
    _sub?.cancel();
    _sub = null;
    // 关闭返回的流，避免消费者 `await for` 在 cancel 后永久挂起（与
    // ModelManager.cancelChat 行为一致）。
    if (_controller != null && !_controller!.isClosed) {
      _controller!.close();
    }
    _controller = null;
  }

  @override
  bool get supportsPlanning => false;

  @override
  bool get isPlanningImplemented => false;

  /// 本地 GBNF 在采样层强约束，保证结构化输出干净 JSON。
  @override
  bool get supportsStructuredOutput => true;

  @override
  bool get isLocal => true;

  @override
  Future<LlmEndpointStatus> checkStatus() async {
    // 本地端点：[LlamadartRuntime] 由 [ModelManager] 在模型加载后创建并持有
    // [InferenceChannel]，其存在即代表本地引擎通道可用；「未下载/内存不足/扫描失败」
    // 等本地维度由 UI 层 [_tryAutoLoadChatModel] 精确引导（依赖 Riverpod notifier），
    // core 层不耦合 feature 层，故此处不伪造这些维度，统一返回 available。
    return const LlmEndpointStatus.available();
  }

  @override
  Future<void> ensureReady({ModelInfo? chatModel}) async {
    // 本地端点：委托 [LocalLlmResourceManager.ensureChatLoaded] 按需加载
    // [chatModel]（槽位互斥 + 幂等复用 + 闲置卸载）。决策 2 方案 Y 将加载逻辑
    // 收敛于此（业务层无需判断 isLocal / 触碰 resources）。
    // 未注入 manager 时退化为 noop（测试 Fake 通道或无需加载的场景，与
    // [releaseResources] 一致），避免 Fake 环境误抛。
    final manager = _resourceManager;
    if (manager == null) return;
    if (chatModel == null) {
      // 幂等兜底：调用方未携带 chatModel 但 chat 槽引擎已就绪（如模型经其他
      // 入口装载、notifier 提前 return 复用现状）-> 信任现状，短路返回。
      // 否则仍抛 StateError（真实未配置且未就绪，前置防御应拦截）。
      if (manager.isChatLoaded) return;
      throw StateError('未配置聊天模型');
    }
    await manager.ensureChatLoaded(chatModel);
  }

  @override
  Future<void> releaseResources() async {
    // 本地端点：委托 [LocalLlmResourceManager] 引用计数释放原生引擎权重与
    // GPU/CPU 内存。走 unload（引用递减，归零才 dispose）而非 forceUnload，
    // 以兼容 AI 助手与智能回复共享本地模型的场景，不会误杀对端。
    // 未注入 manager 时退化为 noop（测试 Fake 通道）。
    final manager = _resourceManager;
    if (manager == null) return;
    try {
      await manager.dispose();
    } catch (e, st) {
      // 释放失败不阻断端点切换，仅记录。
      // ignore: avoid_print
      print('[LlamadartRuntime] releaseResources 失败：$e\n$st');
    }
  }

  /// 将本地角色名映射为 llamadart 枚举（未知角色回退 user）。
  LlamaChatRole _role(String role) => switch (role) {
    'system' => LlamaChatRole.system,
    'assistant' => LlamaChatRole.assistant,
    _ => LlamaChatRole.user,
  };
}
