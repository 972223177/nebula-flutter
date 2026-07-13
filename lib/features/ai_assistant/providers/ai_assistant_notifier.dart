import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/llm/llm_providers.dart';
import '../../../core/services/llm/model_manager.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/utils/providers.dart';
import '../../model_management/data/models/model_info.dart'; // kModelScopeModels
import '../../model_management/providers/model_provider.dart';
import '../data/models/ai_chat_state.dart';
import '../data/models/ai_message.dart';
import '../data/models/character_role.dart';
import '../data/repositories/ai_chat_history_repo.dart';
import '../data/repositories/character_role_repo.dart';
import '../data/services/async_lock.dart';
import '../data/services/context_compressor.dart';
import '../data/services/external_service_router.dart';
import '../data/services/input_sanitizer.dart';
import '../data/services/llm_context_builder.dart';
import '../data/tool_handlers/weather_tool_handler.dart';
import 'ai_assistant_partial_text_provider.dart';

/// AI 助手 Notifier（页面级 ViewModel，autoDispose）。
///
/// ## 生命周期管理
///
/// `autoDispose` Provider 在页面销毁时触发 `onDispose`，本 Notifier 通过
/// `_disposed` flag 守卫所有后续状态变更与持久化写入：
///
/// - `_setState(s)`：state 设置的安全包装（dispose 后 no-op）
/// - `if (_disposed) return`：每个 await 之后的关键守卫点
///
/// 关键设计取舍：**接受部分写入**
/// - dispose 期间已 append 的 user message 不会被撤销，下次打开页面能看到
/// - dispose 期间已 truncate 的历史（regenerate/selectCharacter）不会被回滚
/// - 这些情况下 UI 已经不可用，data persistence 优先保证下次访问的一致性
class AiAssistantNotifier extends Notifier<AiChatState> {
  late final AiChatHistoryRepo _historyRepo;
  late final CharacterRoleRepo _characterRepo;
  late final LlmContextBuilder _contextBuilder;
  late final InputSanitizer _sanitizer;
  late final ExternalServiceRouter _externalRouter;
  late final ContextCompressor _compressor;
  final _lock = AsyncLock();
  bool _disposed = false;

  @override
  AiChatState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final manager = ref.watch(modelManagerProvider);
    final dio = Dio();

    _historyRepo = AiChatHistoryRepo(ref.watch(aiAssistantMessagesDaoProvider));
    _characterRepo = CharacterRoleRepo();
    _contextBuilder = LlmContextBuilder();
    _sanitizer = InputSanitizer();

    _externalRouter = ExternalServiceRouter(
      weather: WeatherToolHandler(dio),
      sanitizer: _sanitizer,
    );

    _compressor = ContextCompressor(manager);

    // 监听 chat 槽状态（ValueNotifier 手动监听）
    manager.status.addListener(_onChatStatusChanged);

    ref.onDispose(() {
      _disposed = true;
      manager.status.removeListener(_onChatStatusChanged);
      ref.read(modelManagerProvider).cancelChat();
      _lock.dispose();
      // _historyRepo 无需显式 dispose（DB 即 SSOT，无 cache/Stream 资源）
    });

    Future.microtask(() => _init(prefs, manager));
    return const AiRestoring();
  }

  /// 安全 state setter：dispose 后 no-op，避免 Riverpod 抛
  /// "Cannot use ref after dispose"。
  void _setState(AiChatState newState) {
    if (_disposed) return;
    state = newState;
  }

  /// 调试日志（仅 debug mode 输出）
  void _debugSkip(String op) {
    if (kDebugMode) {
      debugPrint('[AiAssistantNotifier] $op skipped: notifier disposed');
    }
  }

  void _onChatStatusChanged() {
    if (_disposed) return;
    final manager = ref.read(modelManagerProvider);
    final s = manager.status.value;
    if (s is! ModelLoadStatusReady && state is AiReady) {
      unawaited(_ensureChatLoaded());
    }
  }

  // ── 初始化 ──

  Future<void> _init(SharedPreferences prefs, ModelManager manager) async {
    if (_disposed) return;
    try {
      // 历史消息已由 Drift 持久化（启动时 watchAll stream 自动填充 cache）。
      // 角色配置仍走 SharedPreferences，需 init。
      await _characterRepo.init(prefs);
      if (_disposed) return;

      final character = _characterRepo.getCurrent();
      final messages = await _historyRepo.loadAll();
      if (_disposed) return;

      if (!manager.isReady) {
        _setState(const AiModelLoading('正在装载模型...'));
        if (_disposed) return;
        await _ensureChatLoaded();
        if (_disposed) return;
        if (state is AiError) return;
      }

      if (_disposed) return;
      if (messages.isEmpty) {
        _setState(AiWelcome(
          characterName: character.name,
          suggestedQuestions:
              _suggestedQuestions[character.id] ?? ['今天天气怎么样？'],
        ));
      } else {
        _setState(AiReady(messages: messages));
      }
    } on Object catch (e) {
      if (!_disposed) {
        _setState(AiError(messages: const [], errorMessage: '初始化失败: $e'));
      }
    }
  }

  // ── 公共方法 ──

  Future<void> sendMessage(String rawText) async {
    await _lock.synchronized(() => _sendMessageInternal(rawText));
  }

  Future<void> _sendMessageInternal(String rawText) async {
    if (_disposed) return;
    if (state is AiGenerating || state is AiModelLoading) return;

    final text = _sanitizer.validate(rawText);

    await _ensureChatLoaded();
    if (_disposed) return;
    if (state is AiError) return;

    final weatherResult = await _externalRouter.route(text);
    if (_disposed) {
      _debugSkip('sendMessage after weather route');
      return;
    }

    final userMsg = AiMessage.create(role: AiMessageRole.user, content: text);
    await _historyRepo.append(userMsg);
    // 接受 userMsg 已持久化；dispose 期间不会进入 inference
    if (_disposed) return;

    final messages = await _historyRepo.loadAll();
    if (_disposed) return;
    _setState(AiGenerating(messages: messages));
    if (_disposed) return;

    final character = _characterRepo.getCurrent();
    final context = _contextBuilder.buildContext(
      messages: messages,
      character: character,
      injectedContent: weatherResult,
    );

    try {
      final result = await _runInference(context);
      if (_disposed) return;
      if (result.isNotEmpty) {
        final assistantMsg = AiMessage.create(
          role: AiMessageRole.assistant,
          content: result,
        );
        await _historyRepo.append(assistantMsg);
        if (_disposed) return;
      }
    } on Object {
      // 流中断：保留已 streamed 的部分
      final partial = ref.read(aiAssistantPartialTextProvider);
      if (partial.isNotEmpty) {
        await _historyRepo.append(AiMessage.create(
          role: AiMessageRole.assistant,
          content: '$partial\n\n[回复中断]',
        ));
        if (_disposed) return;
      }
    }

    if (_disposed) return;
    // 清空 partialText provider（流结束）
    ref.read(aiAssistantPartialTextProvider.notifier).set('');
    _setState(AiReady(messages: await _historyRepo.loadAll()));
    if (_disposed) return;

    // 在 _lock.synchronized 内执行压缩+持久化，与其他写操作串行化。
    // 这样 compressor 不会与 clearHistory / regenerate / deleteMessage 等
    // 并发，避免"用户清空后 compressor 又把压缩列表写回"的 race。
    unawaited(_lock.synchronized(() async {
      if (_disposed) return;
      final messages = await _historyRepo.loadAll();
      if (_disposed) return;
      final compressed = await _compressor.compressIfNeeded(
        messages: messages,
        maxTokens: character.maxTokens,
        systemPromptTokens:
            _contextBuilder.buildSystemPrompt(character).length ~/ 3,
      );
      if (_disposed) return;
      // 仅在长度变化时才写回（无变化则不触发 Stream）
      if (compressed.length != messages.length) {
        await _historyRepo.saveAll(compressed);
        if (_disposed) return;
        final updated = await _historyRepo.loadAll();
        if (_disposed) return;
        // 仅在仍在 AiReady 时刷新（避免覆盖 AiGenerating 等）
        if (state is AiReady) {
          _setState(AiReady(messages: updated));
        }
      }
    }));
  }

  Future<void> stopGeneration() async {
    await _lock.synchronized(() async {
      if (_disposed) return;
      ref.read(modelManagerProvider).cancelChat();
      final partial = ref.read(aiAssistantPartialTextProvider);
      if (partial.isNotEmpty) {
        await _historyRepo.append(AiMessage.create(
          role: AiMessageRole.assistant,
          content: partial,
        ));
        if (_disposed) return;
      }
      if (!_disposed) {
        // 清空 partialText provider
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
        _setState(AiReady(messages: await _historyRepo.loadAll()));
      }
    });
  }

  Future<void> regenerate() async {
    await _lock.synchronized(() async {
      if (_disposed) return;
      final messages = await _historyRepo.loadAll();
      final idx =
          messages.lastIndexWhere((m) => m.role == AiMessageRole.user);
      if (idx < 0) return;
      final truncated = messages.sublist(0, idx + 1);

      // 关键守卫：在做破坏性 truncate 之前再一次确认未 dispose。
      // 防止 saveAll 后 dispose，导致 inference 不发生但数据已截断。
      if (_disposed) return;

      await _historyRepo.saveAll(truncated);
      // ⚠️ 此处若 dispose：truncate 已发生但 inference 不会跑。
      // 接受此结果（下次打开看到 truncated 状态，user 可重新触发）。
      if (_disposed) return;

      await _sendMessageInternal(truncated.last.content);
    });
  }

  Future<void> deleteMessage(String id) async {
    await _lock.synchronized(() async {
      if (_disposed) return;
      final messages = await _historyRepo.loadAll();
      final idx = messages.indexWhere((m) => m.id == id);
      if (idx < 0) return;
      final truncated = messages.sublist(0, idx);

      if (_disposed) return;
      await _historyRepo.saveAll(truncated);
      if (_disposed) return;

      if (truncated.isEmpty) {
        final character = _characterRepo.getCurrent();
        _setState(AiWelcome(
          characterName: character.name,
          suggestedQuestions:
              _suggestedQuestions[character.id] ?? ['今天天气怎么样？'],
        ));
      } else {
        _setState(AiReady(messages: truncated));
      }
    });
  }

  Future<void> clearHistory() async {
    await _lock.synchronized(() async {
      if (_disposed) return;
      if (state is AiGenerating) {
        ref.read(modelManagerProvider).cancelChat();
      }
      await _historyRepo.clear();
      if (_disposed) return;

      final character = _characterRepo.getCurrent();
      _setState(AiWelcome(
        characterName: character.name,
        suggestedQuestions:
            _suggestedQuestions[character.id] ?? ['今天天气怎么样？'],
      ));
    });
  }

  Future<void> selectCharacter(CharacterRole role) async {
    await _lock.synchronized(() async {
      if (_disposed) return;
      if (state is AiGenerating) {
        ref.read(modelManagerProvider).cancelChat();
      }
      await _characterRepo.setCurrent(role.id);
      // setCurrent 已持久化；此后再 dispose 时角色不会回滚（接受）
      if (_disposed) return;

      final messages = await _historyRepo.loadAll();
      int totalTokens = 0;
      for (final m in messages) {
        totalTokens += m.tokenCount;
      }

      // 历史截断前的关键守卫
      if (_disposed) return;
      if (totalTokens > role.maxTokens * 0.8) {
        const keep = 6;
        if (messages.length > keep) {
          await _historyRepo.saveAll(messages.sublist(messages.length - keep));
          // truncate 已发生；接受该状态
          if (_disposed) return;
        }
      }

      if (_disposed) return;
      final current = await _historyRepo.loadAll();
      if (current.isEmpty) {
        _setState(AiWelcome(
          characterName: role.name,
          suggestedQuestions:
              _suggestedQuestions[role.id] ?? ['今天天气怎么样？'],
        ));
      } else {
        _setState(AiReady(messages: current));
      }
    });
  }

  // ── 私有 ──

  Future<void> _ensureChatLoaded() async {
    if (_disposed) return;
    final manager = ref.read(modelManagerProvider);
    if (manager.isReady) return;

    final s = manager.status.value;
    if (s is ModelLoadStatusLoading) {
      // 等待其他模块加载：每个 tick 检查 disposed，避免长延时后还跑
      for (var i = 0; i < 60 && !manager.isReady && !_disposed; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (manager.status.value is ModelLoadStatusError) break;
      }
      if (_disposed) return;
    }
    if (manager.isReady) return;

    for (var attempt = 0; attempt < 2; attempt++) {
      if (_disposed) return;
      try {
        _setState(const AiModelLoading('正在装载模型...'));
        if (_disposed) return;
        final id =
            await ref.read(modelProviderProvider.notifier).getDefaultModelId();
        if (_disposed) return;
        final model = _findModelById(id);
        if (model == null) {
          _setState(const AiError(
            messages: [],
            errorMessage: '未找到模型，请先在模型管理中下载',
          ));
          return;
        }
        await manager.load(model, slot: ModelSlot.chat, contextSize: 2048);
        return;
      } on Object catch (e) {
        if (attempt == 1 && !_disposed) {
          _setState(
              AiError(messages: const [], errorMessage: '模型加载失败: $e'));
        }
      }
    }
  }

  /// 从已知模型列表中查找。
  ModelInfo? _findModelById(String id) {
    for (final model in kModelScopeModels) {
      if (model.id == id) return model;
    }
    return null;
  }

  Future<String> _runInference(List<LlamaChatMessage> context) async {
    if (_disposed) return '';
    final manager = ref.read(modelManagerProvider);
    final buffer = StringBuffer();
    try {
      await for (final chunk
          in manager.generateStream(context, maxTokens: 512)) {
        if (_disposed) break; // dispose 后立即停止流处理
        buffer.write(chunk);
        // H2 修复：partialText 写入独立 Provider，避免每个 chunk 触发整个
        // ListView 整体 rebuild（只 rebuild 依赖 partialText 的 streaming bubble）。
        ref.read(aiAssistantPartialTextProvider.notifier).set(
            buffer.toString());
      }
    } on Object {
      // 流中断，buffer 已有内容被外部捕获
    }
    return buffer.toString();
  }

  static const Map<String, List<String>> _suggestedQuestions = {
    'builtin_default': ['今天天气怎么样？', '给我讲个笑话', '推荐一部电影吧'],
    'builtin_cool': ['今天好无聊', '你觉得人生的意义是什么？'],
    'builtin_gentle': ['最近很焦虑', '给我推荐一本书吧'],
    'builtin_energetic': ['今天好开心！', '给我打打气吧'],
    'builtin_sarcastic': ['今天好无聊', '我觉得自己好失败'],
  };
}

/// AI 助手 Notifier Provider（页面级，autoDispose）。
final aiAssistantNotifierProvider =
    NotifierProvider.autoDispose<AiAssistantNotifier, AiChatState>(
  AiAssistantNotifier.new,
);
