import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/widgets/top_notification.dart';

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

/// 角色推荐问题集。提到顶层 const，供顶层函数 [suggestedQuestionsFor] 直接访问
/// （类成员无法被顶层函数引用）。
const Map<String, List<String>> _suggestedQuestions = {
  'builtin_default': ['今天天气怎么样？', '给我讲个笑话', '推荐一部电影吧'],
  'builtin_cool': ['今天好无聊', '你觉得人生的意义是什么？'],
  'builtin_gentle': ['最近很焦虑', '给我推荐一本书吧'],
  'builtin_energetic': ['今天好开心！', '给我打打气吧'],
  'builtin_sarcastic': ['今天好无聊', '我觉得自己好失败'],
};

/// 取角色对应的推荐问题；未配置该角色时回退到通用默认 [builtin_default]，
/// 避免欢迎态在多处硬编码单条回退问题（R1）。
///
/// 提取为同库顶层函数（非私有），便于单测直接覆盖回退分支。
List<String> suggestedQuestionsFor(String id) =>
    _suggestedQuestions[id] ?? _suggestedQuestions['builtin_default']!;

class AiAssistantNotifier extends Notifier<AiChatState> {
  late final AiChatHistoryRepo _historyRepo;
  late final CharacterRoleRepo _characterRepo;
  late final LlmContextBuilder _contextBuilder;
  late final InputSanitizer _sanitizer;
  late final ExternalServiceRouter _externalRouter;
  late final ContextCompressor _compressor;
  final _lock = AsyncLock();
  bool _disposed = false;

  /// 活跃生成代际 ID。每次进入推理前递增；中断操作（stop/selectCharacter/
  /// clearHistory）置 [_generationAborted] 标记当前代际被中止，使已取消的
  /// 推理在收尾临界区跳过重复落库（详见 B 锁重构修复）。
  int _genSeq = 0;
  bool _generationAborted = false;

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
      onWeatherStart: () => TopNotification.showInfo('正在查询天气…'),
    );

    _compressor = ContextCompressor(manager);

    // 监听 chat 槽状态（ValueNotifier 手动监听）
    manager.status.addListener(_onChatStatusChanged);

    ref.onDispose(() {
      _disposed = true;
      manager.status.removeListener(_onChatStatusChanged);
      // 注意：onDispose 属于 Riverpod life-cycle，内部禁止 ref.read；
      // 复用 build 中已 watch 的 manager 引用，避免违规断言。
      manager.cancelChat();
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
          suggestedQuestions: suggestedQuestionsFor(character.id),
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
    await _sendMessageInternal(rawText);
  }

  /// 发送消息并驱动一次完整推理流程。
  ///
  /// ## 锁设计（B 锁重构）
  ///
  /// 临界区拆分为三段，关键点是**推理的流式等待不持 `_lock`**：
  /// - 临界区 A（持锁）：校验 + 加载模型 + 外部路由 + 追加 user + 进入生成态；
  /// - 推理等待（**不持锁**）：`generateStream` 的流式 await 释放 `_lock`，
  ///   使 stop/selectCharacter/clearHistory 能插队调用 `cancelChat()` 真正打断；
  /// - 临界区 B（持锁）：落库 assistant 消息 + 清空 partial + 收尾 setState + 压缩。
  ///
  /// 代际令牌 [_genSeq] + [_generationAborted] 保证：若推理被外部中止，
  /// 收尾临界区 B 跳过落库，避免与中断方的 partial 保存重复写入。
  Future<void> _sendMessageInternal(String rawText) async {
    // ── 临界区 A：准备（持锁，但不含长 await 推理） ──
    String? weatherResult;
    var entered = false;
    await _lock.synchronized(() async {
      if (_disposed) return;
      if (state is AiGenerating || state is AiModelLoading) return;
      final text = _sanitizer.validate(rawText);

      await _ensureChatLoaded();
      if (_disposed) return;
      if (state is AiError) return;

      weatherResult = await _externalRouter.route(text);
      if (_disposed) return;

      final userMsg = AiMessage.create(role: AiMessageRole.user, content: text);
      await _historyRepo.append(userMsg);
      // 接受 userMsg 已持久化；dispose 期间不会进入推理
      if (_disposed) return;

      final messages = await _historyRepo.loadAll();
      if (_disposed) return;
      _setState(AiGenerating(messages: messages));
      entered = true;
    });
    if (!entered || _disposed) return;

    // 开启新一轮生成代际（推理等待不持锁，允许中断插队）
    final myGen = ++_genSeq;
    _generationAborted = false;

    final character = _characterRepo.getCurrent();
    final messages = await _historyRepo.loadAll();
    if (_disposed) return;
    final context = _contextBuilder.buildContext(
      messages: messages,
      character: character,
      injectedContent: weatherResult,
    );

    // ── 推理等待（不持锁）：可被中断操作插队 cancel ──
    String? result;
    try {
      result = await _runInference(context);
    } on Object {
      // 流异常：以 partialText 兜底（正常路径下 _runInference 已吞异常返回 buffer）
      result = ref.read(aiAssistantPartialTextProvider);
    }

    // ── 临界区 B：落库 + 收尾（持锁） ──
    await _lock.synchronized(() async {
      // 代际已被外部中止（stop/selectCharacter/clearHistory 已落库）→ 跳过，避免重复
      if (_generationAborted || myGen != _genSeq || _disposed) return;

      if (result != null && result.isNotEmpty) {
        final assistantMsg = AiMessage.create(
          role: AiMessageRole.assistant,
          content: result,
        );
        await _historyRepo.append(assistantMsg);
        if (_disposed) return;
      }
      // 清空 partialText provider（流结束）
      ref.read(aiAssistantPartialTextProvider.notifier).set('');
      _setState(AiReady(messages: await _historyRepo.loadAll()));
      if (_disposed) return;

      // 压缩+持久化（持锁，与其他写操作串行化）。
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
      }).catchError((_) {}));
    });
  }

  Future<void> stopGeneration() async {
    // B 修复核心：先（锁外、同步）打断底层推理流。
    // 原实现整个方法在 _lock 内，被正在进行的推理 await 卡住，cancelChat 永远排不上。
    // 注意：_generationAborted 必须在 cancelChat **之前**（锁外）置位——
    // 否则在途的临界区 B 若先于本锁体拿到 _lock，会读到未置位的标记而重复落库。
    if (state is AiGenerating) {
      _generationAborted = true;
      ref.read(modelManagerProvider).cancelChat();
    }
    await _lock.synchronized(() async {
      if (_disposed) return;
      if (state is! AiGenerating) return; // 已被自然结束或其他路径处理
      final partial = ref.read(aiAssistantPartialTextProvider);
      if (partial.isNotEmpty) {
        await _historyRepo.append(AiMessage.create(
          role: AiMessageRole.assistant,
          content: partial,
        ));
      }
      // 清空 partialText provider
      ref.read(aiAssistantPartialTextProvider.notifier).state = '';
      _setState(AiReady(messages: await _historyRepo.loadAll()));
    });
  }

  Future<void> regenerate() async {
    // 防御性中断：与 stop/clear/select 对齐。若正在生成，先取消并等待在途代际
    // 收尾临界区 B 完成（B 因 _generationAborted 跳过落库，但不会把状态拉回
    // AiReady），故此处显式拉回，避免下方 _sendMessageInternal 的临界区 A
    // 因 state 仍为 AiGenerating 而 no-op，最终卡在生成态。
    // 当前 UI 已在 AiGenerating 隐藏「重新生成」按钮，此举为未来放开时的兜底。
    if (state is AiGenerating) {
      _generationAborted = true;
      ref.read(modelManagerProvider).cancelChat();
      await _lock.synchronized(() async {
        if (_disposed) return;
        // 丢弃正在生成的 partial
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
        _setState(AiReady(messages: await _historyRepo.loadAll()));
      });
    }
    // 计算截断点 + saveAll 持锁；_sendMessageInternal 内部另持锁，故截断后释放再调。
    // 截断到「最后一条 user 之前」（不含）：该 user 由下方 _sendMessageInternal
    // 重新 append——避免 regenerate 产生两条重复 user 消息。
    String? lastUserContent;
    await _lock.synchronized(() async {
      if (_disposed) return;
      final messages = await _historyRepo.loadAll();
      final idx =
          messages.lastIndexWhere((m) => m.role == AiMessageRole.user);
      if (idx < 0) return;
      final truncated = messages.sublist(0, idx);

      // 关键守卫：在做破坏性 truncate 之前再一次确认未 dispose。
      if (_disposed) return;

      await _historyRepo.saveAll(truncated);
      // ⚠️ 此处若 dispose：truncate 已发生但 inference 不会跑。
      // 接受此结果（下次打开看到 truncated 状态，user 可重新触发）。
      if (_disposed) return;
      // 重发「最后一条 user」的内容（该 user 已被截断移除，由 _sendMessageInternal 重新写入）
      lastUserContent = messages[idx].content;
    });
    if (_disposed || lastUserContent == null) return;

    await _sendMessageInternal(lastUserContent!);
  }

  Future<void> deleteMessage(String id) async {
    // 防御性中断：与 stop/clear/select/regenerate 对齐。
    // 当前 UI 未接线删除消息入口，此举为未来放开时的兜底。
    // 与 regenerate 对称：中断后先把状态拉回 AiReady（丢弃 partial），
    // 避免下方删除锁体因 id 不存在提前 return 时，state 卡在 AiGenerating。
    if (state is AiGenerating) {
      _generationAborted = true;
      ref.read(modelManagerProvider).cancelChat();
      await _lock.synchronized(() async {
        if (_disposed) return;
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
        _setState(AiReady(messages: await _historyRepo.loadAll()));
      });
    }
    await _lock.synchronized(() async {
      if (_disposed) return;
      // 若刚才中断了生成（未走上方对称分支时），丢弃残留 partial
      if (state is AiGenerating) {
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
      }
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
          suggestedQuestions: suggestedQuestionsFor(character.id),
        ));
      } else {
        _setState(AiReady(messages: truncated));
      }
    });
  }

  Future<void> clearHistory() async {
    // B 修复核心：先（锁外、同步）打断底层推理流。
    if (state is AiGenerating) {
      _generationAborted = true;
      ref.read(modelManagerProvider).cancelChat();
    }
    await _lock.synchronized(() async {
      if (_disposed) return;
      if (state is AiGenerating) {
        // 清空语义：丢弃正在生成的 partial
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
      }
      await _historyRepo.clear();
      if (_disposed) return;

      final character = _characterRepo.getCurrent();
      _setState(AiWelcome(
        characterName: character.name,
          suggestedQuestions: suggestedQuestionsFor(character.id),
      ));
    });
  }

  Future<void> selectCharacter(CharacterRole role) async {
    // B 修复核心：先（锁外、同步）打断底层推理流。
    if (state is AiGenerating) {
      _generationAborted = true;
      ref.read(modelManagerProvider).cancelChat();
    }
    await _lock.synchronized(() async {
      if (_disposed) return;
      // M6 修复：若在生成中切换角色，先保存 partial 再换（避免丢失）
      if (state is AiGenerating) {
        final partial = ref.read(aiAssistantPartialTextProvider);
        if (partial.isNotEmpty) {
          await _historyRepo.append(AiMessage.create(
            role: AiMessageRole.assistant,
            content: '$partial\n\n[已切换角色，回复中断]',
          ));
        }
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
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
          suggestedQuestions: suggestedQuestionsFor(role.id),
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

    // 其他模块正加载 chat 槽时，复用其加载过程（await 在途完成，
    // 取代原先 500ms×60 的轮询空转）。空闲态（默认 Loading，无在途）会立即返回，
    // 由下方自行 load，不再浪费 30s。
    await manager.whenChatReady();
    if (_disposed) return;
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
}

/// AI 助手 Notifier Provider（页面级，autoDispose）。
final aiAssistantNotifierProvider =
    NotifierProvider.autoDispose<AiAssistantNotifier, AiChatState>(
  AiAssistantNotifier.new,
);
