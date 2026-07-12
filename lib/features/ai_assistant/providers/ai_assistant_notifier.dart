import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/llm/llm_providers.dart';
import '../../../core/services/llm/model_manager.dart';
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

/// AI 助手 Notifier（页面级 ViewModel，autoDispose）。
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

    _historyRepo = AiChatHistoryRepo();
    _characterRepo = CharacterRoleRepo();
    _contextBuilder = LlmContextBuilder();
    _sanitizer = InputSanitizer();

    _externalRouter = ExternalServiceRouter(
      weather: WeatherToolHandler(dio),
      sanitizer: _sanitizer,
    );

    _compressor = ContextCompressor(manager, _historyRepo);

    // 监听 chat 槽状态（ValueNotifier 手动监听）
    manager.status.addListener(_onChatStatusChanged);

    ref.onDispose(() {
      _disposed = true;
      manager.status.removeListener(_onChatStatusChanged);
      ref.read(modelManagerProvider).cancelChat();
      _lock.dispose();
      final s = state;
      final msgs = s is AiReady
          ? s.messages
          : s is AiGenerating
              ? s.messages
              : null;
      if (msgs != null) {
        _historyRepo.saveAll(msgs);
      }
    });

    Future.microtask(() => _init(prefs, manager));
    return const AiRestoring();
  }

  void _onChatStatusChanged() {
    final manager = ref.read(modelManagerProvider);
    final s = manager.status.value;
    if (s is! ModelLoadStatusReady && state is AiReady) {
      unawaited(_ensureChatLoaded());
    }
  }

  // ── 初始化 ──

  Future<void> _init(SharedPreferences prefs, ModelManager manager) async {
    try {
      await _historyRepo.init(prefs);
      await _characterRepo.init(prefs);

      final character = _characterRepo.getCurrent();
      final messages = await _historyRepo.loadAll();

      if (!manager.isReady) {
        state = const AiModelLoading('正在装载模型...');
        await _ensureChatLoaded();
        if (state is AiError) return;
      }

      if (_disposed) return;
      if (messages.isEmpty) {
        state = AiWelcome(
          characterName: character.name,
          suggestedQuestions:
              _suggestedQuestions[character.id] ?? ['今天天气怎么样？'],
        );
      } else {
        state = AiReady(messages: messages);
      }
    } on Object catch (e) {
      if (!_disposed) {
        state = AiError(messages: const [], errorMessage: '初始化失败: $e');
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
    if (state is AiError) return;

    final weatherResult = await _externalRouter.route(text);

    final userMsg = AiMessage.create(role: AiMessageRole.user, content: text);
    await _historyRepo.append(userMsg);

    final messages = await _historyRepo.loadAll();
    state = AiGenerating(messages: messages, partialText: '');
    final character = _characterRepo.getCurrent();
    final context = _contextBuilder.buildContext(
      messages: messages,
      character: character,
      injectedContent: weatherResult,
    );

    try {
      final result = await _runInference(context);
      if (result.isNotEmpty) {
        final assistantMsg = AiMessage.create(
          role: AiMessageRole.assistant,
          content: result,
        );
        await _historyRepo.append(assistantMsg);
      }
    } on Object {
      final s = state;
      final partial = s is AiGenerating ? s.partialText : '';
      if (partial.isNotEmpty) {
        await _historyRepo.append(AiMessage.create(
          role: AiMessageRole.assistant,
          content: '$partial\n\n[回复中断]',
        ));
      }
    }

    if (_disposed) return;
    state = AiReady(messages: await _historyRepo.loadAll());

    unawaited(_compressor.compressIfNeeded(
      maxTokens: character.maxTokens,
      systemPromptTokens:
          _contextBuilder.buildSystemPrompt(character).length ~/ 3,
    ));
  }

  Future<void> stopGeneration() async {
    await _lock.synchronized(() async {
      ref.read(modelManagerProvider).cancelChat();
      final s = state;
      final partial = s is AiGenerating ? s.partialText : '';
      if (partial.isNotEmpty) {
        await _historyRepo.append(AiMessage.create(
          role: AiMessageRole.assistant,
          content: partial,
        ));
      }
      if (!_disposed) {
        state = AiReady(messages: await _historyRepo.loadAll());
      }
    });
  }

  Future<void> regenerate() async {
    await _lock.synchronized(() async {
      final messages = await _historyRepo.loadAll();
      final idx =
          messages.lastIndexWhere((m) => m.role == AiMessageRole.user);
      if (idx < 0) return;
      final truncated = messages.sublist(0, idx + 1);
      await _historyRepo.saveAll(truncated);
      await _sendMessageInternal(truncated.last.content);
    });
  }

  Future<void> deleteMessage(String id) async {
    await _lock.synchronized(() async {
      final messages = await _historyRepo.loadAll();
      final idx = messages.indexWhere((m) => m.id == id);
      if (idx < 0) return;
      final truncated = messages.sublist(0, idx);
      await _historyRepo.saveAll(truncated);
      if (_disposed) return;
      if (truncated.isEmpty) {
        final character = _characterRepo.getCurrent();
        state = AiWelcome(
          characterName: character.name,
          suggestedQuestions:
              _suggestedQuestions[character.id] ?? ['今天天气怎么样？'],
        );
      } else {
        state = AiReady(messages: truncated);
      }
    });
  }

  Future<void> clearHistory() async {
    await _lock.synchronized(() async {
      if (state is AiGenerating) {
        ref.read(modelManagerProvider).cancelChat();
      }
      await _historyRepo.clear();
      if (_disposed) return;
      final character = _characterRepo.getCurrent();
      state = AiWelcome(
        characterName: character.name,
        suggestedQuestions:
            _suggestedQuestions[character.id] ?? ['今天天气怎么样？'],
      );
    });
  }

  Future<void> selectCharacter(CharacterRole role) async {
    await _lock.synchronized(() async {
      if (state is AiGenerating) {
        ref.read(modelManagerProvider).cancelChat();
      }
      await _characterRepo.setCurrent(role.id);

      final messages = await _historyRepo.loadAll();
      int totalTokens = 0;
      for (final m in messages) {
        totalTokens += m.tokenCount;
      }
      if (totalTokens > role.maxTokens * 0.8) {
        const keep = 6;
        if (messages.length > keep) {
          await _historyRepo.saveAll(messages.sublist(messages.length - keep));
        }
      }

      if (_disposed) return;
      final current = await _historyRepo.loadAll();
      state = current.isEmpty
          ? AiWelcome(
              characterName: role.name,
              suggestedQuestions:
                  _suggestedQuestions[role.id] ?? ['今天天气怎么样？'])
          : AiReady(messages: current);
    });
  }

  // ── 私有 ──

  Future<void> _ensureChatLoaded() async {
    final manager = ref.read(modelManagerProvider);
    if (manager.isReady) return;

    final s = manager.status.value;
    if (s is ModelLoadStatusLoading) {
      for (var i = 0; i < 60 && !manager.isReady; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (manager.status.value is ModelLoadStatusError) break;
      }
    }
    if (manager.isReady) return;

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        state = const AiModelLoading('正在装载模型...');
        final id =
            await ref.read(modelProviderProvider.notifier).getDefaultModelId();
        final model = _findModelById(id);
        if (model == null) {
          state = const AiError(
            messages: [],
            errorMessage: '未找到模型，请先在模型管理中下载',
          );
          return;
        }
        await manager.load(model, slot: ModelSlot.chat, contextSize: 2048);
        return;
      } on Object catch (e) {
        if (attempt == 1 && !_disposed) {
          state = AiError(messages: const [], errorMessage: '模型加载失败: $e');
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
    final manager = ref.read(modelManagerProvider);
    final buffer = StringBuffer();
    try {
      await for (final chunk
          in manager.generateStream(context, maxTokens: 512)) {
        buffer.write(chunk);
        final s = state;
        if (s is AiGenerating) {
          state = AiGenerating(messages: s.messages, partialText: buffer.toString());
        }
      }
    } on Object {
      // 流中断，已有内容保留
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
