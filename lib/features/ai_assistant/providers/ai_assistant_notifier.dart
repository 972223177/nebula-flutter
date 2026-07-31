import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/ai_assistant_log.dart';
import '../../../core/widgets/top_notification.dart';

import '../../../core/services/grpc/cancel_scope.dart';
import '../../../core/services/grpc/grpc_codec_provider.dart';
import '../../../core/services/llm/llm_providers.dart';
import '../../../core/services/llm/model_manager.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/utils/providers.dart';
import '../../auth/providers/auth_provider.dart' show tokenManagerProvider;
import '../../model_management/data/models/model_info.dart'; // kModelScopeModels
import '../../model_management/data/repositories/model_scanner.dart';
import '../../model_management/providers/model_provider.dart';
import '../data/models/ai_chat_state.dart';
import '../data/models/ai_message.dart';
import '../data/models/character_role.dart';
import '../data/repositories/ai_chat_history_repo.dart';
import '../data/repositories/character_role_repo.dart';
import '../data/services/async_lock.dart';
import '../data/services/context_compressor.dart';
import '../data/services/external_service_repository.dart';
import '../data/services/input_sanitizer.dart';
import '../data/services/llm_context_builder.dart';
import 'ai_assistant_partial_text_provider.dart';

/// Agent Skill 标记正则（预编译，避免每次 sendMessage 重复编译）。
final _weatherMarkerRegExp = RegExp(r'^\[WEATHER:([^\]]+)\]');
final _searchMarkerRegExp = RegExp(r'^\[SEARCH:([^\]]+)\]');

/// AI 助手 Notifier（页面级 ViewModel，autoDispose）。
///
/// ## 生命周期管理
///
/// `autoDispose` Provider 在页面销毁时触发 `onDispose`，本 Notifier 通过
/// `isDisposing` flag 守卫所有后续状态变更与持久化写入：
///
/// - `_setState(s)`：state 设置的安全包装（dispose 后 no-op）
/// - `if (isDisposing) return`：每个 await 之后的关键守卫点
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

/// 解析 chat 加载用 [ModelInfo]（与 [SmartReplyNotifier] 共享同一套解析规则）。
///
/// 三层回退，确保「任意已下载/自定义 GGUF 设为默认」都能被 [ModelManager.load]
/// 按文件名定位并加载（[ModelManager.finalPathFor] 仅依赖 id 拼路径，
/// 与下载落盘命名一致）：
/// 1. [kModelScopeModels] 预置模型直接命中；
/// 2. [modelScanNotifierProvider] 扫描结果（用户自带 GGUF）取真实
///    sizeBytes / quant 合成；
/// 3. 扫描未覆盖时按 `{dir}/{id}.gguf` 实际字节数兜底。
///
/// 注：assistant 入口 [aiChatAvailableProvider] 已允许「任意非 embedding 模型可用」，
/// 故此处解析必须与之一致（而非只查 [kModelScopeModels] 的残缺实现），否则会出现
/// 「进得去、用不了」的死路（C1）。
Future<ModelInfo> resolveChatModelInfo(Ref ref, String id) async {
  for (final m in kModelScopeModels) {
    if (m.id == id) return m;
  }
  final scan = ref.read(modelScanNotifierProvider);
  if (scan is ModelScanDone) {
    for (final s in scan.models) {
      if (s.id == id) {
        return ModelInfo(
          id: s.id,
          name: s.fileName,
          sizeBytes: s.sizeBytes,
          quant: s.quant ?? '未知',
          url: '',
          isEmbedding: s.isEmbedding,
        );
      }
    }
  }
  // 兜底：扫描未覆盖时按真实文件字节数合成（size 仅供内存预检）。
  final size =
      await ref.read(modelStorageRepositoryProvider).sizeBytesForId(id);
  return ModelInfo(
    id: id,
    name: id,
    sizeBytes: size,
    quant: '未知',
    url: '',
  );
}

class AiAssistantNotifier extends Notifier<AiChatState>
    with CancelScope<AiChatState> {
  late final AiChatHistoryRepo _historyRepo;
  late final CharacterRoleRepo _characterRepo;
  late final LlmContextBuilder _contextBuilder;
  static final _log = const AiAssistantLog('AiAssistantNotifier');
  late final InputSanitizer _sanitizer;
  late final ExternalServiceRepository _externalService;
  late final ContextCompressor _compressor;
  final _lock = AsyncLock();

  /// 活跃生成代际 ID。每次进入推理前递增；中断操作（stop/selectCharacter/
  /// clearHistory）置 [_generationAborted] 标记当前代际被中止，使已取消的
  /// 推理在收尾临界区跳过重复落库（详见 B 锁重构修复）。
  int _genSeq = 0;
  bool _generationAborted = false;

  @override
  AiChatState scopedBuild() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final manager = ref.watch(modelManagerProvider);

    // 用户级隔离（v10）：按当前登录用户构造隔离后的历史 Repo，账号切换时
    // TokenManager.getCurrentUserId() 变化 → Notifier 重建 → 自动加载新账号隔离历史。
    // 兜底 '0' 与 chat_notifier 等 getCurrentUserId() 为 null 时一致。
    final userId = ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    _historyRepo = AiChatHistoryRepo(ref.watch(aiAssistantMessagesDaoProvider), userId);
    _characterRepo = CharacterRoleRepo();
    _contextBuilder = LlmContextBuilder();
    _sanitizer = InputSanitizer();
    // 外部服务（天气/搜索）走 gRPC 代理，不持 API Key。
    _externalService = ExternalServiceRepository(ref.read(grpcCodecProvider));

    _compressor = ContextCompressor(manager);

    // 监听 chat 槽状态（ValueNotifier 手动监听）
    manager.status.addListener(_onChatStatusChanged);

    ref.onDispose(() {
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
    if (isDisposing) return;
    state = newState;
  }

  void _onChatStatusChanged() {
    if (isDisposing) return;
    final manager = ref.read(modelManagerProvider);
    final s = manager.status.value;
    if (s is! ModelLoadStatusReady && state is AiReady) {
      unawaited(_ensureChatLoaded());
    }
  }

  // ── 初始化 ──

  Future<void> _init(SharedPreferences prefs, ModelManager manager) async {
    if (isDisposing) return;
    try {
      // 历史消息已由 Drift 持久化（启动时 watchAll stream 自动填充 cache）。
      // 角色配置仍走 SharedPreferences，需 init。
      await _characterRepo.init(prefs);
      if (isDisposing) return;

      final character = _characterRepo.getCurrent();
      final messages = await _historyRepo.loadAll();
      if (isDisposing) return;

      if (!manager.isReady) {
        _setState(const AiModelLoading('正在装载模型...'));
        if (isDisposing) return;
        await _ensureChatLoaded();
        if (isDisposing) return;
        if (state is AiError) return;
      }

      if (isDisposing) return;
      if (messages.isEmpty) {
        _setState(AiWelcome(
          characterName: character.name,
          suggestedQuestions: suggestedQuestionsFor(character.id),
        ));
      } else {
        _setState(AiReady(messages: messages));
      }
    } on Object catch (e) {
      if (!isDisposing) {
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
  /// - 临界区 A（持锁，含模型加载）：校验 + 加载模型（首条前 load ~600MB
  ///   是数秒级长 await，期间持锁；此时输入栏 disabled，阻塞性可接受）
  ///   + 外部路由 + 追加 user + 进入生成态；
  /// - 推理等待（**不持锁**）：`generateStream` 的流式 await 释放 `_lock`，
  ///   使 stop/selectCharacter/clearHistory 能插队调用 `cancelChat()` 真正打断；
  /// - 临界区 B（持锁）：落库 assistant 消息 + 清空 partial + 收尾 setState；
  ///   **压缩已解耦到锁外**（见下方 P2 注释），不再阻塞下一条发送。
  ///
  /// 代际令牌 [_genSeq] + [_generationAborted] 保证：若推理被外部中止，
  /// 收尾临界区 B 跳过落库，避免与中断方的 partial 保存重复写入。
  Future<void> _sendMessageInternal(String rawText) async {
    _log.info('sendMessage: text="$rawText"');
    // ── 临界区 A：准备（持锁，含模型加载长 await） ──
    // 注：不再前置预处理天气（旧 ExternalServiceRouter.route），
    // 改为 LLM 通过 [WEATHER:城市名] 标记自主触发天气查询（Agent Skill）。
    var entered = false;
    await _lock.synchronized(() async {
      if (isDisposing) return;
      if (state is AiGenerating || state is AiModelLoading) return;
      final text = _sanitizer.validate(rawText);

      await _ensureChatLoaded();
      if (isDisposing) return;
      if (state is AiError) return;

      final userMsg = AiMessage.create(role: AiMessageRole.user, content: text);
      await _historyRepo.append(userMsg);
      _log.debug('sendMessage: userMsg 已持久化, id=${userMsg.id}');
      // 接受 userMsg 已持久化；dispose 期间不会进入推理
      if (isDisposing) return;

      final messages = await _historyRepo.loadAll();
      if (isDisposing) return;
      _setState(AiGenerating(messages: messages));
      _log.debug('sendMessage: 进入生成态');
      entered = true;
    });
    if (!entered || isDisposing) return;

    // 开启新一轮生成代际（推理等待不持锁，允许中断插队）
    final myGen = ++_genSeq;
    _generationAborted = false;

    final character = _characterRepo.getCurrent();
    final messages = await _historyRepo.loadAll();
    if (isDisposing) return;

    // 正则预解析天气：如果用户明确询问某城市天气，直接查天气注入 context，
    // 不依赖 LLM 自己添加 [WEATHER:城市名] 标记（LLM 可能加错城市或编造数据）。
    // LLM 标记作为 fallback：正则未识别时 LLM 可能自己添加标记 -> _executeExternalService。
    String? preInjectedWeather;
    final weatherIntent = _sanitizer.parseWeatherIntent(rawText);
    final city = weatherIntent.city;
    if (city.isNotEmpty) {
      _log.info('sendMessage: 正则预解析天气 city=$city');
      preInjectedWeather = await _externalService.queryWeather(city);
      if (preInjectedWeather == null || preInjectedWeather.isEmpty) {
        _log.warning('sendMessage: 天气查询失败 city=$city');
        preInjectedWeather = null;
      }
    }

    // 第一轮推理：如果预解析已注入天气数据，LLM 直接基于真实数据回答；
    // 否则 LLM 自行判断是否需要天气（可能添加 [WEATHER:城市名] 标记触发 Agent Skill）。
    final context = _contextBuilder.buildContext(
      messages: messages,
      character: character,
      injectedContent: preInjectedWeather,
    );

    // ── 推理等待（不持锁）：可被中断操作插队 cancel ──
    // 首轮正常流式推理（推 partialText）。完成后再检查回答开头是否含
    // [WEATHER:城市名] 标记——LLM 自主判断需天气数据时触发 Agent Skill。
    String? result;
    try {
      result = await _runInference(
        context,
        maxTokens: character.maxTokens,
        streamToUI: true,
      );
    } on Object {
      result = ref.read(aiAssistantPartialTextProvider);
    }
    _log.info('sendMessage: 首轮推理完成, resultLen=${result?.length ?? 0}');

    // ── Agent Skill：LLM 自主触发外部服务 ──
    // 详情见 _executeExternalService 文档。
    result = await _executeExternalService(result, character);

    // ── 临界区 B：落库 + 收尾（持锁） ──
    await _lock.synchronized(() async {
      // 代际已被外部中止（stop/selectCharacter/clearHistory 已落库）→ 跳过，避免重复
      if (_generationAborted || myGen != _genSeq || isDisposing) return;

      if (result != null && result.isNotEmpty) {
        final assistantMsg = AiMessage.create(
          role: AiMessageRole.assistant,
          content: result,
        );
        await _historyRepo.append(assistantMsg);
        if (isDisposing) return;
      } else {
        // U1 修复：推理结果为空（模型只吐空白 / 首个 chunk 前被 cancel）
        // 时不再静默——给出顶部轻提示，避免用户只看到自己的消息而误以为
        // 「卡住」，且无需为每条正常回复都弹提示（仅空结果触发）。
        if (!isDisposing) {
          TopNotification.showInfo('助手暂时没有回复，请稍后重试');
        }
      }
      // 清空 partialText provider（流结束）
      ref.read(aiAssistantPartialTextProvider.notifier).set('');
      _setState(AiReady(messages: await _historyRepo.loadAll()));
      if (isDisposing) return;

      // ── 压缩解耦（P2 修复） ──
      // 旧实现把「LLM 摘要（慢，数秒）+ saveAll」整体包在嵌套 _lock 内；
      // 该嵌套锁在外层临界区 B 释放后才拿到锁并持锁跑摘要，导致下一条
      // sendMessage 的临界区 A 必须等压缩结束才能获取 _lock，输入栏虽已可点
      // 却要干等数秒。
      // 现改为：摘要（慢）在锁外跑，仅 saveAll（快）进锁，且以「锁内重新
      // 读取的当前消息集合」与压缩快照比对一致才写回——避免并发清空/删除/
      // 重生成后把旧快照写回（等价原嵌套锁的互斥语义，但不阻塞下一条）。
      unawaited(() async {
        if (isDisposing) return;
        final snapshot = await _historyRepo.loadAll();
        if (isDisposing) return;
        final compressed = await _compressor.compressIfNeeded(
          messages: snapshot,
          maxTokens: character.maxTokens,
          systemPromptTokens:
              _contextBuilder.buildSystemPrompt(character).length ~/ 3,
        );
        if (isDisposing) return;
        // 无需压缩：长度未变，直接结束（不进锁，零开销）。
        if (compressed.length == snapshot.length) return;
        await _lock.synchronized(() async {
          if (isDisposing) return;
          final current = await _historyRepo.loadAll();
          if (isDisposing) return;
          // race 防护：仅当「当前消息集合」与压缩快照一致时才写回；
          // 期间若被清空/删除/重生成，current 已变化，跳过写回避免覆盖。
          if (!_sameMessageSet(current, snapshot)) return;
          await _historyRepo.saveAll(compressed);
          if (isDisposing) return;
          final updated = await _historyRepo.loadAll();
          if (isDisposing) return;
          // 仅在仍在 AiReady 时刷新（避免覆盖 AiGenerating 等）
          if (state is AiReady) {
            _setState(AiReady(messages: updated));
          }
        }).catchError((_) {});
      }());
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
      if (isDisposing) return;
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
        if (isDisposing) return;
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
      if (isDisposing) return;
      final messages = await _historyRepo.loadAll();
      final idx =
          messages.lastIndexWhere((m) => m.role == AiMessageRole.user);
      if (idx < 0) return;
      final truncated = messages.sublist(0, idx);

      // 关键守卫：在做破坏性 truncate 之前再一次确认未 dispose。
      if (isDisposing) return;

      await _historyRepo.saveAll(truncated);
      // ⚠️ 此处若 dispose：truncate 已发生但 inference 不会跑。
      // 接受此结果（下次打开看到 truncated 状态，user 可重新触发）。
      if (isDisposing) return;
      // 重发「最后一条 user」的内容（该 user 已被截断移除，由 _sendMessageInternal 重新写入）
      lastUserContent = messages[idx].content;
    });
    if (isDisposing || lastUserContent == null) return;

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
        if (isDisposing) return;
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
        _setState(AiReady(messages: await _historyRepo.loadAll()));
      });
    }
    await _lock.synchronized(() async {
      if (isDisposing) return;
      final messages = await _historyRepo.loadAll();
      final idx = messages.indexWhere((m) => m.id == id);
      if (idx < 0) return;
      // C4：系统摘要行（上下文压缩产物）不可被删除，删除它会使上下文
      // 连续性断裂、后续推理丧失摘要上下文。其余消息才允许删除。
      if (messages[idx].role == AiMessageRole.system) return;
      // C4：单条删除——仅移除目标消息，保留其前后历史。
      // 修正原 `sublist(0, idx)` 误删目标及之后所有消息的截断语义。
      final truncated = List<AiMessage>.from(messages)..removeAt(idx);

      if (isDisposing) return;
      await _historyRepo.saveAll(truncated);
      if (isDisposing) return;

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
      if (isDisposing) return;
      if (state is AiGenerating) {
        // 清空语义：丢弃正在生成的 partial
        ref.read(aiAssistantPartialTextProvider.notifier).state = '';
      }
      await _historyRepo.clear();
      if (isDisposing) return;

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
      if (isDisposing) return;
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
      if (isDisposing) return;

      final messages = await _historyRepo.loadAll();
      int totalTokens = 0;
      for (final m in messages) {
        totalTokens += m.tokenCount;
      }

      // 历史截断前的关键守卫
      if (isDisposing) return;
      if (totalTokens > role.maxTokens * 0.8) {
        const keep = 6;
        if (messages.length > keep) {
          await _historyRepo.saveAll(messages.sublist(messages.length - keep));
          // truncate 已发生；接受该状态
          if (isDisposing) return;
        }
      }

      if (isDisposing) return;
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
    if (isDisposing) return;
    final manager = ref.read(modelManagerProvider);

    // 其他模块正加载 chat 槽时，复用其加载过程（await 在途完成，
    // 取代原先 500ms×60 的轮询空转）。空闲态（默认 Loading，无在途）会立即返回，
    // 由下方自行 load，不再浪费 30s。
    await manager.whenChatReady();
    if (isDisposing) return;
    if (manager.isReady) return;

    // 当前角色决定加载窗口（KV cache）与生成上限（X2：统一以 character.maxTokens
    // 为准，避免底层加载窗口仍是 2048 而与角色阈值语义不一致）。
    final character = _characterRepo.getCurrent();
    for (var attempt = 0; attempt < 2; attempt++) {
      if (isDisposing) return;
      try {
        _setState(const AiModelLoading('正在装载模型...'));
        if (isDisposing) return;
        final id =
            await ref.read(modelProviderProvider.notifier).getDefaultModelId();
        if (isDisposing) return;
        // C1/X2：解析覆盖「预置 + 扫描自定义 GGUF + 文件名兜底」三层，
        // 不存在「自定义默认模型找不到」的死路（旧 _findModelById 仅查预置）。
        final model = await resolveChatModelInfo(ref, id);
        await manager.load(
          model,
          slot: ModelSlot.chat,
          contextSize: character.maxTokens,
        );
        return;
      } on Object catch (e) {
        if (attempt == 1 && !isDisposing) {
          _setState(
              AiError(messages: const [], errorMessage: '模型加载失败: $e'));
        }
      }
    }
  }

  // ── Agent Skill ──

  /// 处理 LLM 回答中的外部服务标记，触发 gRPC 调用并重跑推理。
  ///
  /// 检测回答开头的标记：
  /// - [WEATHER:城市名] → 调用服务端天气代理，返回格式化天气文本
  /// - [SEARCH:查询词]  → 调用服务端搜索代理，返回格式化搜索结果
  ///
  /// 有标记且数据获取成功时：清除标记 → 注入数据 → 第二轮推理 → 返回最终回复。
  /// 无标记或获取失败时：原样返回 [result]（初版 LLM 回答）。
  Future<String?> _executeExternalService(
      String? result, CharacterRole character) async {
    if (result == null || result.isEmpty) return result;

    String? injectedData;
    final weatherMarker = _weatherMarkerRegExp.firstMatch(result);
    final searchMarker = _searchMarkerRegExp.firstMatch(result);

    // ── 天气标记处理 ──
    if (weatherMarker != null) {
      final city = weatherMarker.group(1)!;
      final cleaned = result.replaceAll(weatherMarker.group(0)!, '').trim();
      _log.info('sendMessage: 检测到天气标记 city=$city');
      ref.read(aiAssistantPartialTextProvider.notifier).set(cleaned);

      injectedData = await _externalService.queryWeather(city);
      if (injectedData != null && injectedData.isNotEmpty) {
        _log.info('sendMessage: 天气查询成功, dataLen=${injectedData.length}');
      } else {
        _log.warning('sendMessage: 天气查询失败');
        return '⚠️ 天气查询暂时不可用，以下为 AI 推测（可能不准确）：\n\n$cleaned';
      }
    }

    // ── 搜索标记处理 ──
    if (searchMarker != null) {
      final query = searchMarker.group(1)!;
      final cleaned = result.replaceAll(searchMarker.group(0)!, '').trim();
      _log.info('sendMessage: 检测到搜索标记 query=$query');
      ref.read(aiAssistantPartialTextProvider.notifier).set(cleaned);

      final searchResult = await _externalService.webSearch(query);
      if (searchResult == '') {
        TopNotification.showInfo('搜索服务免费配额已用完');
        _log.warning('sendMessage: 搜索配额耗尽');
        return cleaned;
      } else if (searchResult != null && searchResult.isNotEmpty) {
        _log.info('sendMessage: 搜索成功, dataLen=${searchResult.length}');
        injectedData = searchResult;
      } else {
        _log.warning('sendMessage: 搜索失败');
        return cleaned;
      }
    }

    // ── 有注入数据时重跑推理 ──
    if (injectedData != null && injectedData.isNotEmpty && !isDisposing) {
      final newMessages = await _historyRepo.loadAll();
      if (isDisposing) return result;
      final newContext = _contextBuilder.buildContext(
        messages: newMessages,
        character: character,
        injectedContent: injectedData,
      );
      try {
        final newResult = await _runInference(
          newContext,
          maxTokens: character.maxTokens,
          streamToUI: true,
        );
        if (newResult.isNotEmpty && !isDisposing) {
          _log.info('sendMessage: 外部服务推理完成, resultLen=${newResult.length}');
          return newResult;
        }
      } on Object {
        _log.warning('sendMessage: 外部服务重跑推理失败');
      }
    }
    return result;
  }

  // ── 工具方法 ──

  /// 比较两个消息列表是否为同一「消息集合」（id 顺序无关、数量一致）。
  ///
  /// 用于压缩写回的 race 防护：仅当当前消息集合与压缩快照一致时，
  /// 才把压缩结果写回，避免并发清空/删除/重生成后把旧快照覆盖回去。
  bool _sameMessageSet(List<AiMessage> a, List<AiMessage> b) {
    if (a.length != b.length) return false;
    final aIds = a.map((m) => m.id).toSet();
    final bIds = b.map((m) => m.id).toSet();
    return aIds.difference(bIds).isEmpty;
  }

  Future<String> _runInference(
    List<LlamaChatMessage> context, {
    required int maxTokens,
    bool streamToUI = true,
  }) async {
    if (isDisposing) return '';
    final manager = ref.read(modelManagerProvider);
    final buffer = StringBuffer();
    final startMs = DateTime.now().millisecondsSinceEpoch;
    _log.debug('推理开始: contextLen=${context.length}, maxTokens=$maxTokens, streamToUI=$streamToUI');
    try {
      await for (final chunk
          in manager.generateStream(context, maxTokens: maxTokens)) {
        if (isDisposing) break;
        buffer.write(chunk);
        // 仅 [streamToUI] 时才推 partialText 到 UI。
        // 参数由调用方控制：首轮推理推 partialText（用户看到流式效果），
        // 第二轮推理（Agent Skill 重跑）同样推——不再有"静默"模式。
        if (streamToUI) {
          ref.read(aiAssistantPartialTextProvider.notifier).set(
              buffer.toString());
        }
      }
    } on Object {
      // 流中断，buffer 已有内容被外部捕获
    }
    final elapsed = DateTime.now().millisecondsSinceEpoch - startMs;
    _log.info('流式消费完成: ${buffer.length} chars, ${elapsed}ms, streamToUI=$streamToUI');
    return buffer.toString();
  }
}

/// AI 助手 Notifier Provider（页面级，autoDispose）。
final aiAssistantNotifierProvider =
    NotifierProvider.autoDispose<AiAssistantNotifier, AiChatState>(
  AiAssistantNotifier.new,
);
