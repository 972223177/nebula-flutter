import 'dart:async';

import 'package:flutter/material.dart' show Navigator, showDialog;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_dialog.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show approvalManagerProvider;
import 'package:nebula_flutter/core/services/llm/llm_providers.dart' show modelManagerProvider;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/context_window_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart'
    show globalNavigatorKeyProvider;
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart' show AgentTracer;
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/utils/providers.dart' show sharedPreferencesProvider;
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/external_service_repository.dart'
    show ExternalServiceGateway, externalServiceRepositoryProvider;
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_llm_skill.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/context_compressor.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/input_sanitizer.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_tracer_provider.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart' show modelInfoById;

/// AI 助手对话 Notifier（T7 体系全量迁移版）。
///
/// 职责：持有当前会话状态机，调度 [AssistantSessionRepo]（持久化 SSOT）+
/// [AssistantService]（编排：上下文构造 / 工具回填 / 单源落盘）+
/// [RagRetriever] / [ContextWindowManager]（RAG）+ [ContextCompressor]（历史压缩）。
///
/// 模型基于 T7 [AssistantPersona] / [AssistantSessionMessage]。
///
/// 注：[CharacterRole] 仍由播种层（[CharacterRoleRepo]）活跃使用，并非废弃。
/// 旧 [AiMessage] 模型与 [AiChatHistoryRepo] 已在本次重构中移除，活跃链路统一
/// 切到 [AssistantSessionMessage] / [AssistantSessionRepo]，本 Notifier 与编排层
/// 均不再引用任何旧模型。
///
/// 说明：Riverpod 3.3.2 已移除 `FamilyNotifier`，本 Notifier 改为单例
/// [NotifierProvider]（AI 助手当前为单会话，默认 session 由 [AssistantSessionRepo]
/// 内部 ensureDefaultSession 确定，无需 family 参数）。
final aiAssistantNotifierProvider =
    NotifierProvider<AIAssistantNotifier, AiChatState>(
  AIAssistantNotifier.new,
);

/// 部分流式文本 Provider（H2 review 修复）定义在 [aiAssistantPartialTextProvider]。
class AIAssistantNotifier extends Notifier<AiChatState> {
  // 依赖（scopedBuild 内构造）
  late AssistantSessionRepo _repo;
  late AssistantService _service;
  late RagRetriever _ragRetriever;
  late ContextWindowManager _contextWindow;
  late InSessionMemoryStore _memoryStore;
  late ContextCompressor _compressor;
  late ModelManager _modelManager;
  late LlmContextBuilder _contextBuilder;
  late ExternalServiceGateway _externalService;
  late AgentTracer _tracer;

  // 当前会话
  String _sessionId = '';
  AssistantPersona? _currentPersona;
  final List<AssistantSessionMessage> _messages = [];

  // 并发安全：串行化所有写会话操作（send/regenerate/delete/clear/compress）
  Future<void> _serial = Future.value();
  // 代际令牌：屏蔽已取消的异步推理结果
  int _idToken = 0;
  // 生命周期守卫：dispose 后拒绝所有副作用
  bool _disposed = false;
  // 当前流式订阅（用于 stopGeneration）
  StreamSubscription<String>? _currentSubscription;

  // 初始化完成信号：_seedAndInit 完成后 complete，供测试/调用方 await，
  // 避免 build() 中 unawaited(_seedAndInit()) 与 tearDown 关闭 db 的竞态。
  final Completer<void> _seedCompleter = Completer<void>();

  /// 串行化写操作，避免并发写会话产生竞态。
  Future<void> _runSerialized(Future<void> Function() op) {
    final prev = _serial;
    final completer = Completer<void>();
    _serial = completer.future;
    return prev.then((_) async {
      try {
        await op();
      } finally {
        if (!completer.isCompleted) completer.complete();
      }
    });
  }

  @override
  AiChatState build() {
    // scopedBuild 逻辑（family 参数 = sessionId，仅做标识）
    final db = ref.watch(appDatabaseProvider);
    _modelManager = ref.watch(modelManagerProvider);
    _externalService = ref.watch(externalServiceRepositoryProvider);
    _contextBuilder = const LlmContextBuilder();
    _tracer = ref.watch(aiAssistantTracerProvider);

    // T11：审批桥接——经 globalNavigatorKeyProvider 弹 ApprovalDialog（仿
    // smart_reply_provider），使人格化聊天首调经 ApprovalManager 决策。
    // 涉 LLM 的 AssistantLlmSkill（involvesLLM=true）默认需审批；
    // 全局信任 / 永久信任模式直接放行。
    ref.read(approvalManagerProvider).dialogHandler = (call) async {
      final navCtx = ref.read(globalNavigatorKeyProvider).currentContext;
      if (navCtx == null) return const ApprovalRejected();
      final decision = await showDialog<ApprovalDecision>(
        context: navCtx,
        builder: (_) => ApprovalDialog(
          call: call,
          onResult: (d) => Navigator.of(navCtx).pop(d),
        ),
      );
      return decision ?? const ApprovalRejected();
    };

    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

    _repo = AssistantSessionRepo(
      db.assistantSessionsDao,
      db.assistantPersonasDao,
      db.assistantSessionMessagesDao,
      userId,
    );

    // 确保内置人格播种 + 默认会话存在（T10.1）
    _seedAndInit();

    ref.onDispose(() {
      _disposed = true;
      _currentSubscription?.cancel();
    });

    return const AiRestoring();
  }

  Future<void> _seedAndInit() async {
    if (_disposed) {
      if (!_seedCompleter.isCompleted) _seedCompleter.complete();
      return;
    }
    try {
      await _repo.seedBuiltinPersonas();
      _sessionId = await _repo.ensureDefaultSession();
      _memoryStore = InSessionMemoryStore(_repo, sessionId: _sessionId);
      _ragRetriever = RagRetriever(_modelManager);
      _contextWindow = ContextWindowManager();
      _compressor = ContextCompressor(_modelManager);
      _service = AssistantService(
        sessionRepo: _repo,
        memoryStore: _memoryStore,
        modelManager: _modelManager,
        contextWindowManager: _contextWindow,
        contextBuilder: _contextBuilder,
        retriever: _ragRetriever,
        externalRepo: _externalService,
      );

      // 当前人格：SP 持久化（key 切换为 persona id），默认取内置 default
      final prefs = ref.read(sharedPreferencesProvider);
      final savedPersonaId = prefs.getString('ai_assistant_current_persona');
      final personas = await _repo.loadPersonas();
      if (personas.isEmpty) {
        state = AiError(
          sessionId: _sessionId,
          messages: const [],
          errorMessage: '人格加载失败',
          character: const AssistantPersona(
            id: 'builtin_default',
            userId: '0',
            name: '小星',
            createdAt: 0,
          ),
        );
        return;
      }
      _currentPersona = personas.firstWhere(
        (p) => p.id == savedPersonaId,
        orElse: () => personas.firstWhere(
          (p) => p.id == 'builtin_default',
          orElse: () => personas.first,
        ),
      );

      await _loadSession();
    } finally {
      if (!_seedCompleter.isCompleted) _seedCompleter.complete();
    }
  }

  /// 初始化完成信号：[_seedAndInit] 完成后 resolved，供测试/调用方 await，
  /// 确保 build() 内 unawaited 初始化结束后才操作 db。
  Future<void> get ready => _seedCompleter.future;

  Future<void> _loadSession() async {
    if (_disposed || _currentPersona == null) return;
    final history = await _repo.loadMessages(_sessionId);

    if (!_disposed) {
      _messages
        ..clear()
        ..addAll(history);
      if (_messages.isEmpty) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: _currentPersona!.name,
          characterEmoji: _currentPersona!.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(_currentPersona!.name),
        );
      } else {
        state = AiReady(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
      }
    }
  }

  // ——— 公共方法（签名保持，内部切 T7 体系） ———

  /// 发送用户消息。
  ///
  /// 生命周期：记录用户消息 → 启动流式生成 → 流式更新 partialText →
  /// 工具标记回填 → 记录助手消息 → state 就绪。
  Future<void> sendMessage(String text) async {
    text = text.trim();
    if (text.isEmpty || _currentPersona == null) return;
    // P7-T4 修复：聊天输入在落库/送模型前净化，剥离 Llama 控制 token、
    // 零宽/控制字符，超长截断至 4000，防止 prompt injection 与 context 溢出。
    // 净化后若变空（如纯控制 token）或触发拒绝，与现有空消息早退行为一致，静默返回。
    try {
      text = InputSanitizer().validate(text);
    } on InputRejectedException {
      return;
    }
    if (text.isEmpty || _currentPersona == null) return;

    final token = ++_idToken;

    await _runSerialized(() async {
      if (_disposed) return;

      // 1. 记录用户消息（单源落盘经 AssistantService）
      final userMsg = AssistantSessionMessage(
        id: const Uuid().v4(),
        userId: _repo.userId,
        sessionId: _sessionId,
        role: AssistantMessageRole.user,
        content: text,
        tokenCount: estimateTokens(text),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      await _service.recordUserMessage(message: userMsg);
      if (_disposed) return;
      _messages.add(userMsg);
      state = AiGenerating(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
    });

    await _runInference(token, text);
  }

  /// 停止当前生成（取消流式订阅 + 回到就绪态）。
  ///
  /// 注意：流式结果仅在 [onDone] 时经 [_finalizeAssistant] 落盘，
  /// 中途 cancel 不会残留部分 assistant 消息，故直接回到就绪态即可。
  Future<void> stopGeneration() async {
    // 先使当前推理代际失效：cancel 后 async* 流仍可能触发 onDone，
    // onDone 内的 _finalizeAssistant 凭 token 校验会直接 early-return，
    // 避免"已停止"却被落库一份 assistant 或把状态切回 AiGenerating。
    _idToken++;
    await _currentSubscription?.cancel();
    _currentSubscription = null;
    if (_disposed) return;
    ref.read(aiAssistantPartialTextProvider.notifier).state = '';
    state = AiReady(
      sessionId: _sessionId,
      messages: List.of(_messages),
      character: _currentPersona!,
    );
  }

  /// 切换当前人格（持久化到 SP）。
  Future<void> selectCharacter(String personaId) async {
    await _runSerialized(() async {
      if (_disposed) return;
      final personas = await _repo.loadPersonas();
      final target = personas.where((p) => p.id == personaId).firstOrNull;
      if (target == null) return;
      _currentPersona = target;

      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setString('ai_assistant_current_persona', personaId);

      // 切人格不清空会话（与旧 CharacterRole 行为一致：会话跨角色共享）
      if (_messages.isEmpty) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: target.name,
          characterEmoji: target.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(target.name),
        );
      } else {
        state = AiReady(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
      }
    });
  }

  /// 清空当前会话历史（持久化层删除，内存清空）。
  Future<void> clearHistory() async {
    await _runSerialized(() async {
      if (_disposed) return;
      await _repo.clearSession(_sessionId);
      _messages.clear();
      _memoryStore.clearRuntime();
      final persona = _currentPersona;
      if (persona != null) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: persona.name,
          characterEmoji: persona.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(persona.name),
        );
      }
    });
  }

  /// 重新生成最后一条助手回复（删除 last assistant，重新推理）。
  Future<void> regenerate() async {
    final token = ++_idToken;

    AssistantSessionMessage? lastUser;
    String? lastUserContent;
    await _runSerialized(() async {
      if (_disposed) return;
      // 找到最后一条 user 消息作为重发输入
      for (var i = _messages.length - 1; i >= 0; i--) {
        if (_messages[i].role == AssistantMessageRole.user) {
          lastUser = _messages[i];
          lastUserContent = _messages[i].content;
          break;
        }
      }
      if (lastUser == null) return;
      state = AiGenerating(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
    });

    if (lastUserContent != null) {
      // WR-06：删除末尾连续 assistant 消息的副作用延迟到审批通过后才执行，
      // 避免审批被拒时已删消息无法补回（旧实现在 _runInference 前已删除并落库）。
      await _runInference(
        token,
        lastUserContent!,
        onApproved: () {
          while (_messages.isNotEmpty &&
              _messages.last.role == AssistantMessageRole.assistant) {
            final removed = _messages.removeLast();
            unawaited(_repo.deleteMessage(removed.id));
          }
          // 删除后刷新生成态，使界面立即反映已移除待重生成的 assistant 消息。
          state = AiGenerating(
            sessionId: _sessionId,
            messages: List.of(_messages),
            character: _currentPersona!,
          );
        },
      );
    }
  }

  /// 删除指定消息（含其后的后续消息级联）。
  Future<void> deleteMessage(String messageId) async {
    await _runSerialized(() async {
      if (_disposed) return;
      final idx = _messages.indexWhere((m) => m.id == messageId);
      if (idx == -1) return;
      final toRemove = _messages.sublist(idx);
      _messages.removeRange(idx, _messages.length);
      for (final m in toRemove) {
        await _repo.deleteMessage(m.id);
      }
      if (_messages.isEmpty && _currentPersona != null) {
        state = AiWelcome(
          sessionId: _sessionId,
          characterName: _currentPersona!.name,
          characterEmoji: _currentPersona!.avatarEmoji,
          suggestedQuestions: suggestedQuestionsFor(_currentPersona!.name),
        );
      } else {
        state = AiReady(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
      }
    });
  }

  /// 重试（从错误态重发最后一条 user）。
  Future<void> retry() => regenerate();

  // ——— 内部推理流程（消费 AssistantService 编排） ———

  /// [onApproved] 在审批通过、流式生成开始前回调（如 regenerate 删除旧 assistant
  /// 消息）。放在审批之后执行，避免审批被拒时副作用已发生（WR-06 数据丢失）。
  Future<void> _runInference(
    int token,
    String userQuery, {
    void Function()? onApproved,
  }) async {
    if (_disposed || _currentPersona == null) return;

    try {
      // 1. 构造上下文（含天气注入 / RAG / 窗口裁剪）—— 经 T7 编排层
      final request = await _service.buildRequest(
        sessionId: _sessionId,
        persona: _currentPersona!,
        userQuery: userQuery,
        maxTokens: _currentPersona!.maxTokens,
      );

      // T11：审批拦截（SkillCall 挂 AssistantLlmSkill，involvesLLM=true 默认需审批）
      _tracer.trace('assistant_llm.approve.start', data: {
        'personaId': _currentPersona!.id,
        'query': userQuery,
      });
      final approval = await ref
          .read(approvalManagerProvider)
          .request(SkillCall(AssistantLlmSkill.instance, {
            'personaId': _currentPersona!.id,
            'query': userQuery,
          }));
      if (approval is! ApprovalApproved) {
        _tracer.trace('assistant_llm.approve.rejected', data: {
          'personaId': _currentPersona!.id,
        });
        // 用户拒绝 → 回到就绪态，不消耗本轮推理
        state = AiReady(
          sessionId: _sessionId,
          messages: List.of(_messages),
          character: _currentPersona!,
        );
        return;
      }
      _tracer.trace('assistant_llm.approve.granted', data: {
        'personaId': _currentPersona!.id,
      });

      // 审批通过后再执行调用方副作用（如 regenerate 删除旧 assistant 消息），
      // 确保被拒时不会丢失已删内容（WR-06）。
      onApproved?.call();

      // 2. 流式生成
      final full = StringBuffer();
      _tracer.trace('assistant_llm.generate.start', data: {
        'personaId': _currentPersona!.id,
        'maxTokens': _currentPersona!.maxTokens,
      });
      final stream = _modelManager.generateStream(
        request.messages,
        maxTokens: _currentPersona!.maxTokens,
        temp: 0.7,
      );
      // WR-03：启动新推理前先取消上一轮可能仍在进行的流式订阅，避免
      // _currentSubscription 被覆盖导致旧 StreamSubscription 泄漏（且旧
      // async* 生成器空转浪费算力）。代际令牌已保证旧回调 early-return，
      // 此处仅负责释放底层订阅资源。
      await _currentSubscription?.cancel();
      _currentSubscription = null;
      _currentSubscription = stream.listen(
        (chunk) {
          if (_disposed || token != _idToken) return;
          full.write(chunk);
          ref.read(aiAssistantPartialTextProvider.notifier).state =
              full.toString();
        },
        onDone: () async {
          if (_disposed || token != _idToken) return;
          _tracer.trace('assistant_llm.generate.done', data: {
            'personaId': _currentPersona!.id,
          });
          await _finalizeAssistant(token, full.toString());
        },
        onError: (e) async {
          if (_disposed || token != _idToken) return;
          _tracer.trace('assistant_llm.generate.error', data: {
            'personaId': _currentPersona!.id,
            'error': e.toString(),
          });
          await _handleError(e);
        },
        cancelOnError: true,
      );
    } on Object catch (e) {
      await _handleError(e);
    }
  }

  Future<void> _finalizeAssistant(int token, String rawFull) async {
    if (_disposed || token != _idToken) return;

    // 工具标记回填（[WEATHER:]/[SEARCH:] → 实际结果，返回 ⟦...⟧）
    final toolEnriched = await _service.runTools(rawFull);
    final finalContent =
        toolEnriched != rawFull ? toolEnriched : rawFull;

    final assistantMsg = AssistantSessionMessage(
      id: const Uuid().v4(),
      userId: _repo.userId,
      sessionId: _sessionId,
      role: AssistantMessageRole.assistant,
      content: finalContent,
      tokenCount: estimateTokens(finalContent),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    await _runSerialized(() async {
      if (_disposed) return;
      await _service.recordAssistantMessage(
        message: assistantMsg,
        toolEnriched: toolEnriched != rawFull ? toolEnriched : null,
      );
      _messages.add(assistantMsg);
      state = AiReady(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
    });

    ref.read(aiAssistantPartialTextProvider.notifier).state = '';

    // 3. 异步压缩检测（不阻塞主流程）
    unawaited(_maybeCompress());
  }

  Future<void> _handleError(Object e) async {
    if (_disposed) return;
    ref.read(aiAssistantPartialTextProvider.notifier).state = '';
    state = AiError(
      sessionId: _sessionId,
      messages: List.of(_messages),
      errorMessage: e.toString(),
      character: _currentPersona!,
    );
  }

  /// 历史压缩（[ContextCompressor] 基于 AssistantSessionMessage）。
  Future<void> _maybeCompress() async {
    if (_disposed || _currentPersona == null) return;
    await _runSerialized(() async {
      if (_disposed) return;
      final systemTokens = estimateTokens(_currentPersona!.systemPrompt);
      final compressed = await _compressor.compressIfNeeded(
        messages: List.of(_messages),
        maxTokens: _currentPersona!.maxTokens,
        systemPromptTokens: systemTokens,
        personaId: _currentPersona!.id,
      );
      if (compressed != _messages) {
        _messages
          ..clear()
          ..addAll(compressed);
        await _repo.saveAll(_sessionId, compressed);
        state = AiReady(
        sessionId: _sessionId,
        messages: List.of(_messages),
        character: _currentPersona!,
      );
      }
    });
  }

  // ——— 工具方法（保留） ———

  /// 根据角色名返回推荐问题。
  List<String> suggestedQuestionsFor(String characterName) {
    return _suggestedQuestions[characterName] ?? _suggestedQuestions['default']!;
  }

  static const Map<String, List<String>> _suggestedQuestions = {
    'default': [
      '你好，介绍一下你自己',
      '你能帮我做什么？',
      '讲一个有趣的故事',
    ],
    '小星': [
      '今天天气怎么样？',
      '帮我查一下最新的科技新闻',
      '用一句话解释量子计算',
    ],
    '小月': [
      '推荐一本值得读的书',
      '如何保持每天的好心情？',
      '给我一些放松的建议',
    ],
    '阿杰': [
      '帮我写一段产品文案',
      '这个点子怎么样？',
      '给我一些创意灵感',
    ],
  };

  /// 解析当前聊天模型信息（用于 UI 展示）。
  Future<Map<String, dynamic>> resolveChatModelInfo() async {
    final id = _modelManager.loadedModelId;
    if (id == null) return {'name': '未加载', 'size': 0, 'params': ''};
    final info = modelInfoById(id);
    return {
      'name': info.name,
      'size': info.sizeBytes,
      'params': info.quant,
    };
  }
}
