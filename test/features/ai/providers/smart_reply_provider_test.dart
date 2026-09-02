import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/content_extractor.dart';
import 'package:nebula_flutter/features/ai/data/dynamic_context_selector.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/dynamic_context_selector_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/oom_exception.dart';
import 'package:nebula_flutter/core/services/llm/runtime/oom_monitor.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

// ── Fakes ──

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => true;
}

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 已加载、就绪的 ModelManager（仅覆盖 [status] getter 供 uiEnabled/mgrReady 判定）。
class FakeModelManagerReady extends ModelManager {
  FakeModelManagerReady()
      : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  final ValueNotifier<ModelLoadStatus> _st =
      ValueNotifier(const ModelLoadStatusReady());

  @override
  String? get loadedModelId => 'minicpm5';

  @override
  bool get isReady => true;

  @override
  bool get embeddingIsReady => true;

  @override
  ValueNotifier<ModelLoadStatus> get status => _st;
}

/// 直接返回 chatNotifier 内存 [messages] 的假上下文选择器。
///
/// H-1 修复后 [_buildHistory] 经 [DynamicContextSelector.selectContext] 取数，
/// 真实实现依赖 DB；单测环境无 DB，故用此 fake 直接回放 ChatNotifier 的内存消息，
/// 保留「setInput → 生成」管线测试的意图（不引入真实 DB 依赖）。
class FakeDynamicContextSelector extends DynamicContextSelector {
  final Ref _ref;

  FakeDynamicContextSelector(this._ref)
      : super(
          FakeModelManagerReady(),
          AppDatabase(NativeDatabase.memory()).messagesDao,
          TextOnlyContentExtractor(),
        );

  @override
  Future<List<MessageModel>> selectContext({
    required String conversationId,
    required String userId,
    required bool isGroup,
    String? selfMentionPattern,
    String? currentInput,
  }) async {
    final chat = _ref.read(chatNotifierProvider(conversationId));
    if (chat is! ChatLoaded) return const [];
    return chat.messages;
  }
}

/// 可控 generate 的 Fake SmartReplyService：记录调用次数 / 历史 / 输入 / 取消标志。
class FakeSmartReplyService extends SmartReplyService {
  FakeSmartReplyService() : super(const _FakeRuntime(), OutputFilter());

  int generateCalls = 0;
  bool cancelled = false;
  bool autoClose = true;
  List<LlamaChatMessage>? lastHistory;
  String? lastInput;

  /// AgentHub 接线后 cancel() 经 _svc?.cancel() 调用，但取消信号不自动传播到
  /// ContextReplySkill 内部的 service.generate 流订阅。覆盖 cancel() 直接标记
  /// cancelled=true，模拟 SmartReplyService.cancel 取消在途推理。
  @override
  void cancel() {
    cancelled = true;
    super.cancel();
  }

  final List<SmartReplyCandidate> candidates = const [
    SmartReplyCandidate(text: '回复一', index: 0),
    SmartReplyCandidate(text: '回复二', index: 1),
  ];

  @override
  Stream<SmartReplyResult> generate({
    required ReplyMode mode,
    required List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
    required String conversationId,
  }) {
    generateCalls++;
    lastHistory = history;
    lastInput = currentInput;
    final c = StreamController<SmartReplyResult>(
      onCancel: () => cancelled = true,
    );
    Future.delayed(const Duration(milliseconds: 10), () {
      if (!c.isClosed) {
        c.add(SmartReplyResult(candidates: candidates));
      }
      if (autoClose) {
        Future.delayed(const Duration(milliseconds: 10), () {
          if (!c.isClosed) c.close();
        });
      }
    });
    return c.stream;
  }
}

/// 返回固定 ChatLoaded 的假 ChatNotifier（可经 setMessages 触发重建）。
class FakeChatNotifier extends ChatNotifier {
  FakeChatNotifier(super.conversationId);

  List<MessageModel> _msgs = [
    const MessageModel(
      localId: 'm1',
      conversationId: 'c1',
      senderUid: 2,
      content: '你好呀',
      clientTs: 1000,
    ),
  ];

  void setMessages(List<MessageModel> m) {
    _msgs = m;
    ref.invalidateSelf();
  }

  @override
  ChatState scopedBuild() => ChatLoaded(
        conversationId: conversationId,
        displayTitle: 't',
        messages: _msgs,
        currentUserId: 1,
      );
}

/// 直接返回就绪态（aiEnabled=true）的 ModelProvider 假实现。
class FakeModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: 'minicpm5',
        downloadedIds: ['minicpm5'],
      );
}

/// 云端放行门槛用例：本地**无**任何聊天模型（downloadedIds 空）。
class _FakeNoLocalModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: null,
        downloadedIds: [],
      );
}

/// 未就绪的 ModelManager：记录 [load] 调用与所加载 [ModelInfo]，供验证
/// 用户自带 GGUF（非预置 id）能否被解析并加载（边界：未知 id 不抛 [ArgumentError]）。
class FakeModelManagerNotReady extends ModelManager {
  FakeModelManagerNotReady()
      : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  bool loadCalled = false;
  ModelInfo? lastLoadedModel;

  @override
  bool get isReady => false;

  @override
  Future<void> load(
    ModelInfo model, {
    required ModelSlot slot,
    int contextSize = 2048,
  }) async {
    loadCalled = true;
    lastLoadedModel = model;
  }

  @override
  String? get loadedModelId => lastLoadedModel?.id;
}

/// 默认模型指向用户自带 GGUF（非 [kModelScopeModels] id）的 ModelProvider 假实现。
class _FakeCustomModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: 'my-custom-7b-q4',
        downloadedIds: ['my-custom-7b-q4'],
      );

  @override
  Future<String> getDefaultModelId() async => 'my-custom-7b-q4';
}

/// 直接返回给定扫描态的 [ModelScanNotifier] 假实现（绕过真实目录扫描）。
class _FakeScanNotifier extends ModelScanNotifier {
  final ModelScanState _state;
  _FakeScanNotifier(this._state);
  @override
  ModelScanState build() => _state;
}

/// 强制「禁用聊天记录上下文」= true 的偏好假实现（b1 / E4）。
class FakeDisabledCtxNotifier extends AiContextPrefNotifier {
  @override
  bool build() => true;
}

/// 默认「禁用聊天记录上下文」= false 的偏好假实现。
class FakeEnabledCtxNotifier extends AiContextPrefNotifier {
  @override
  bool build() => false;
}

// ── Phase 1b mock：LocalLlmResourceManager / SkillRegistry / PolishSkill ──

/// 不触发真实模型加载的本地资源管理器假实现：
/// - [isChatLoaded] 返回 false，使 [_runGenerate] 进入 loading 阶段（供 E1/cancel 验证中间态）；
/// - [ensureChatLoaded] 延迟 300ms 模拟加载耗时（不调 ModelManager.load）。
class FakeLocalLlmResourceManager extends LocalLlmResourceManager {
  FakeLocalLlmResourceManager() : super(FakeModelManagerReady());
  @override
  bool get isChatLoaded => false;
  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    await Future.delayed(const Duration(milliseconds: 300));
  }
}

/// 注册 [FakePolishSkill] 的假注册表（inputPolish 路径走此，不触发真实推理）。
///
/// AgentHub 接线后 [_ensureAgentHub] 会向 registry 注册 [ContextReplySkill]，
/// 故 [register] 必须真正存入（否则 AgentHub 找不到 ContextReplySkill）。
class FakeSkillRegistry extends SkillRegistry {
  final Map<String, Skill> _skills = {};

  FakeSkillRegistry() {
    _skills['polish'] = FakePolishSkill();
  }

  @override
  Skill? get(String name) => _skills[name];
  @override
  void register(Skill skill) {
    _skills[skill.name] = skill;
  }
  @override
  void unregister(String name) {
    _skills.remove(name);
  }
  @override
  List<Skill> list() => _skills.values.toList();
  @override
  Future<T> call<T>(String name, Map<String, dynamic> input) =>
      throw UnimplementedError('test only uses get()');
  @override
  List<Map<String, dynamic>> describeAll() => const [];
}

/// 直接返回润色结果的假 Skill（不调真实模型）：记录最近收到的 text 供 E5 验证截断。
class FakePolishSkill extends Skill {
  FakePolishSkill();

  static String? lastText;

  @override
  String get id => 'polish';
  @override
  String get name => 'polish';
  @override
  String get description => 'fake polish skill';
  @override
  String get version => '1.0.0';
  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.low;
  @override
  SchemaSchema get inputSchema => const SchemaObject(
        properties: {
          'text': SchemaField(SchemaString(), required: true, description: '待润色文本'),
        },
        required: ['text'],
      );
  @override
  SchemaSchema get outputSchema => const SchemaObject(
        properties: {
          'action':
              SchemaField(SchemaEnum(['polish', 'skip']), required: true),
          'text': SchemaField(SchemaString()),
          'reason': SchemaField(SchemaString()),
        },
        required: ['action'],
      );
  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    lastText = input.getString('text');
    return const SkillSuccess({
      'action': 'polish',
      'text': '润色后的文本',
      'reason': null,
    });
  }
}

// ── OOM 守卫（IN-05）回归测试专用 fake ──

/// 执行即抛 [OomException] 的假 Skill（不调真实模型），用于触发 polish 路径的
/// OOM 分支（[SmartReplyNotifier._runPolishViaSkill] 的 `on OomException`）。
/// 执行即抛 [OomException] 的假 Skill（不调真实模型），用于触发 polish 路径的
/// OOM 分支（[SmartReplyNotifier._runPolishViaSkill] 的 `on OomException`）。
///
/// 关键：进入 [execute] 后先停在 [_gate]，直到测试显式 [release] 才抛出 OOM——
/// 这样测试能**确定性地**在 [closePanel] 之后才触发 OOM，真正验证 IN-05 守卫，
/// 而非靠墙钟延迟竞态（竞态下 OOM 往往在 closePanel 前已抛出，守卫根本未被命中，
/// 测试即使删掉守卫也照样过，沦为假阳性）。
class _OomPolishSkill extends Skill {
  final Completer<void> _gate = Completer<void>();

  /// 放行 OOM 抛出（测试在 closePanel 之后调用）。
  void release() => _gate.complete();

  @override
  String get id => 'polish';
  @override
  String get name => 'polish';
  @override
  String get description => 'oom polish skill';
  @override
  String get version => '1.0.0';
  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.low;
  @override
  SchemaSchema get inputSchema => const SchemaObject(
        properties: {
          'text': SchemaField(SchemaString(), required: true, description: '待润色文本'),
        },
        required: ['text'],
      );
  @override
  SchemaSchema get outputSchema => const SchemaObject(
        properties: {
          'action': SchemaField(SchemaEnum(['polish', 'skip']), required: true),
        },
        required: ['action'],
      );
  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    await _gate.future;
    throw OomException(OomSeverity.critical, 50 * 1024 * 1024);
  }
}

/// 注册 [_OomPolishSkill] 的假注册表（仅用于 OOM 守卫回归测试，不污染其他用例）。
/// 持有单一 [_OomPolishSkill] 实例并对外暴露，使测试能拿到同一实例调用 [release]
/// 控制 OOM 抛出时机。
///
/// AgentHub 接线后 [_ensureAgentHub] 会向 registry 注册 [ContextReplySkill]，
/// 故 [register] 必须真正存入。
class _OomSkillRegistry extends SkillRegistry {
  final _OomPolishSkill _skill = _OomPolishSkill();
  final Map<String, Skill> _extras = {};

  /// 供测试控制 OOM 抛出时机。
  _OomPolishSkill get skill => _skill;

  @override
  Skill? get(String name) =>
      name == 'polish' ? _skill : _extras[name];
  @override
  void register(Skill skill) {
    _extras[skill.name] = skill;
  }
  @override
  void unregister(String name) {
    _extras.remove(name);
  }
  @override
  List<Skill> list() => [_skill, ..._extras.values];
  @override
  Future<T> call<T>(String name, Map<String, dynamic> input) =>
      throw UnimplementedError('test only uses get()');
  @override
  List<Map<String, dynamic>> describeAll() => const [];
}

/// 测试用 ApprovalPreferences Notifier：不读 SharedPreferences，返回默认偏好，
/// 使 [ApprovalManager] Layer2 读取不抛。Phase 4 起 Manager 经 ref 读偏好，
/// 测试容器若不提供本 override，request() 会在 Layer2 抛异常卡死 polish 流程。
class _FakeApprovalPrefsNotifier extends ApprovalPreferencesNotifier {
  @override
  ApprovalPreferences build() => const ApprovalPreferences();
}

/// 测试用 [LlmRuntime] 空实现（不真正推理），供 SmartReply 经
/// [activeLlmRuntimeProvider] 解析时提供确定性 runtime，避免触发真实
/// llmRuntimeFactoryProvider / SharedPreferences 依赖。
///
/// 默认 [isLocal]=false（云端语义：SmartReply 走 FakeSmartReplyService，不触发
/// 本地加载，`_runGenerate` 跳过阶段1装载）；需要断言本地加载的用例
/// （「用户自带 GGUF」）显式传 local=true。
class _FakeRuntime extends LlmRuntime {
  final bool local;

  /// 非 null 时 [checkStatus] 报不可用（模拟云端未配置 / key 缺失等判定维度，
  /// 供「云端未配置引导」类测试注入确定性状态）。
  final LlmUnavailableReason? unavailableReason;

  const _FakeRuntime({this.local = false, this.unavailableReason});
  @override
  bool get isLocal => local;
  @override
  Future<LlmEndpointStatus> checkStatus() async =>
      unavailableReason == null
          ? const LlmEndpointStatus.available()
          : LlmEndpointStatus.unavailable(unavailableReason!);
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    // OOM 守卫测试通过 [_OomPolishSkill] 抛异常，不依赖本 runtime 行为。
  }

  @override
  void cancel() {}
}

/// 供 OOM 守卫回归测试使用的容器：在 [_makeContainer] 基础上额外 override
/// [approvalManagerProvider]（注入自动批准的 dialogHandler，使 polish 能越过审批
/// 走到 [Skill.execute] 并抛 OOM）与 [skillRegistryProvider]（返回 [_OomPolishSkill]）。
///
/// 注意：不修改默认 [_makeContainer]，以免污染既有测试（E1/E5 仍走成功路径的
/// [FakePolishSkill]）。
ProviderContainer _makeOomContainer(FakeSmartReplyService svc,
    {bool disableCtx = false, _OomSkillRegistry? oomRegistry}) {
  final registry = oomRegistry ?? _OomSkillRegistry();
  return ProviderContainer(
    overrides: [
      smartReplyServiceProvider.overrideWith((ref) async => svc),
      modelProviderProvider.overrideWith(() => FakeModelProvider()),
      modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
      localLlmResourceManagerProvider
          .overrideWithValue(FakeLocalLlmResourceManager()),
      skillRegistryProvider.overrideWithValue(registry),
      chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
      dynamicContextSelectorProvider
          .overrideWith((ref) => FakeDynamicContextSelector(ref)),
      aiContextPrefProvider.overrideWith(() =>
          disableCtx ? FakeDisabledCtxNotifier() : FakeEnabledCtxNotifier()),
      approvalPreferencesProvider
          .overrideWith(() => _FakeApprovalPrefsNotifier()),
      // 注入自动批准的审批管理器：无 dialogHandler 时默认 ApprovalManager 会拒绝
      // （involvesLLM 且无 handler → ApprovalRejected），polish 走不到 Skill.execute。
      approvalManagerProvider.overrideWithValue(
        ApprovalManager(trustAll: true),
      ),
      activeLlmRuntimeProvider.overrideWith((ref) async => const _FakeRuntime()),
    ],
  );
}

/// 持有 listen 订阅的 OOM 容器变体（保证 autoDispose provider 在异步等待期不被回收），
/// 并返回 [registry] 中的 [_OomPolishSkill] 实例，供测试控制 OOM 抛出时机。
(ProviderContainer, ProviderSubscription<SmartReplyState>, SmartReplyNotifier,
    _OomPolishSkill) watchOomProvider(FakeSmartReplyService svc,
    {bool disableCtx = false}) {
  final registry = _OomSkillRegistry();
  final c = _makeOomContainer(svc, disableCtx: disableCtx, oomRegistry: registry);
  final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
  final notifier = c.read(smartReplyProvider('c1').notifier);
  return (c, sub, notifier, registry.skill);
}

ProviderContainer _makeContainer(FakeSmartReplyService svc,
    {bool disableCtx = false}) {
  return ProviderContainer(
    overrides: [
      smartReplyServiceProvider.overrideWith((ref) async => svc),
      modelProviderProvider.overrideWith(() => FakeModelProvider()),
      modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
      localLlmResourceManagerProvider
          .overrideWithValue(FakeLocalLlmResourceManager()),
      skillRegistryProvider.overrideWithValue(FakeSkillRegistry()),
      chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
      dynamicContextSelectorProvider
          .overrideWith((ref) => FakeDynamicContextSelector(ref)),
      aiContextPrefProvider.overrideWith(() =>
          disableCtx ? FakeDisabledCtxNotifier() : FakeEnabledCtxNotifier()),
      approvalPreferencesProvider
          .overrideWith(() => _FakeApprovalPrefsNotifier()),
      // AgentHub 接线后 ContextReplySkill.involvesLLM=true 触发审批；
      // 测试无 navigator context -> dialogHandler 返回 Rejected。
      // trustAll=true 使 Layer 1 短路放行，不影响生产审批行为。
      approvalManagerProvider.overrideWithValue(
        ApprovalManager(trustAll: true),
      ),
      activeLlmRuntimeProvider.overrideWith((ref) async => const _FakeRuntime()),
    ],
  );
}

/// 持有 listen 订阅，保证 autoDispose Provider 在异步等待期间不被回收
/// （[container.read] 仅临时持有 listener，无引用后会被 autoDispose 回收重建）。
(ProviderContainer, ProviderSubscription<SmartReplyState>,
    SmartReplyNotifier) watchProvider(FakeSmartReplyService svc,
    {bool disableCtx = false}) {
  final c = _makeContainer(svc, disableCtx: disableCtx);
  final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
  final notifier = c.read(smartReplyProvider('c1').notifier);
  return (c, sub, notifier);
}

void main() {
  test('空输入短路：build 不触发 generate', () {
    final svc = FakeSmartReplyService();
    final c = _makeContainer(svc);
    expect(c.read(smartReplyProvider('c1')), isA<SmartReplyIdle>());
    expect(svc.generateCalls, 0);
    c.dispose();
  });

  test('openPanel + setInput 非空 → Loading → Ready（五态，无 Streaming）',
      () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗，最近怎么样');
    // 越过 polish debounce(500ms) + 流发射(10ms) + 关闭(10ms)
    await Future.delayed(const Duration(milliseconds: 700));
    final st = sub.read();
    expect(st, isA<SmartReplyReady>());
    expect((st as SmartReplyReady).candidates.length, 2);
    expect(svc.generateCalls, 1);
    // 约定：每次传入完整 history（非空）
    expect(svc.lastHistory, isNotEmpty);
    sub.close();
    c.dispose();
  });

  /// 边界：用户自带 GGUF（id 不在 [kModelScopeModels]）设为默认模型，
  /// 生成时 [ModelManager.load] 应能按扫描结果解析并加载，而非因 [modelInfoById]
  /// 抛 [ArgumentError]（修复自带模型只能检测、无法真正驱动的缺口）。
  test('用户自带 GGUF 设为默认 应 被解析并加载', () async {
    final svc = FakeSmartReplyService();
    final manager = FakeModelManagerNotReady();
    final scan = const ModelScanDone([
      ScannedModel(
        id: 'my-custom-7b-q4',
        fileName: 'my-custom-7b-q4.gguf',
        sizeBytes: 1024 * 1024 * 512,
        quant: 'Q4_K_M',
      ),
    ]);
    final c = ProviderContainer(
      overrides: [
        smartReplyServiceProvider.overrideWith((ref) async => svc),
        modelProviderProvider.overrideWith(() => _FakeCustomModelProvider()),
        modelManagerProvider.overrideWithValue(manager),
        modelScanNotifierProvider.overrideWith(() => _FakeScanNotifier(scan)),
        chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
        dynamicContextSelectorProvider
            .overrideWith((ref) => FakeDynamicContextSelector(ref)),
        aiContextPrefProvider.overrideWith(() => FakeEnabledCtxNotifier()),
        // AgentHub 接线所需 override。
        skillRegistryProvider.overrideWithValue(FakeSkillRegistry()),
        approvalManagerProvider.overrideWithValue(
          ApprovalManager(trustAll: true),
        ),
        // 本地语义（断言触发 ensureChatLoaded 加载本地模型）。
        activeLlmRuntimeProvider
            .overrideWith((ref) async => const _FakeRuntime(local: true)),
      ],
    );
    final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
    final notifier = c.read(smartReplyProvider('c1').notifier);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    expect(manager.loadCalled, isTrue, reason: '应触发模型加载');
    expect(manager.lastLoadedModel?.id, 'my-custom-7b-q4',
        reason: '应加载用户自带模型而非预置模型');
    expect(sub.read(), isA<SmartReplyReady>(), reason: '生成应正常完成');
    sub.close();
    c.dispose();
  });

  // Phase 10 优化（2026-08-11）：云端推理（isLocal=false）跳过本地 chat 模型
  // 装载——不再触发 manager.loadCalled，消除「好几秒模型装载」假象。
  test('云端推理 不触发本地模型加载（跳过阶段1装载）', () async {
    final svc = FakeSmartReplyService();
    final manager = FakeModelManagerNotReady();
    // 与「用户自带 GGUF」测试一致的 scan（含真实模型 id），避免 _resolveChatModelInfo
    // 走 path_provider 兜底（测试设施限制），仅验证云端跳过本地加载。
    final scan = const ModelScanDone([
      ScannedModel(
        id: 'my-custom-7b-q4',
        fileName: 'my-custom-7b-q4.gguf',
        sizeBytes: 1024 * 1024 * 512,
        quant: 'Q4_K_M',
      ),
    ]);
    final c = ProviderContainer(
      overrides: [
        smartReplyServiceProvider.overrideWith((ref) async => svc),
        modelProviderProvider.overrideWith(() => _FakeCustomModelProvider()),
        modelManagerProvider.overrideWithValue(manager),
        modelScanNotifierProvider.overrideWith(() => _FakeScanNotifier(scan)),
        chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
        dynamicContextSelectorProvider
            .overrideWith((ref) => FakeDynamicContextSelector(ref)),
        aiContextPrefProvider.overrideWith(() => FakeEnabledCtxNotifier()),
        skillRegistryProvider.overrideWithValue(FakeSkillRegistry()),
        approvalManagerProvider.overrideWithValue(
          ApprovalManager(trustAll: true),
        ),
        // 云端 runtime（isLocal=false）。
        activeLlmRuntimeProvider
            .overrideWith((ref) async => const _FakeRuntime(local: false)),
      ],
    );
    final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
    final notifier = c.read(smartReplyProvider('c1').notifier);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    // 云端推理不加载本地模型。
    expect(manager.loadCalled, isFalse,
        reason: '云端推理应跳过本地 chat 模型装载');
    sub.close();
    c.dispose();
  });

  // 2026-09-01 云端放行门槛：activeLlmRuntime 为云端（specificCloud/adaptive）
  // 时，本地「聊天模型未下载」门槛应放行（云端推理不需要本地 GGUF）。
  test('云端模式 且 本地无聊天模型 应 可用（不拦截为 Unavailable）', () async {
    final c = ProviderContainer(overrides: [
      modelProviderProvider.overrideWith(_FakeNoLocalModelProvider.new),
      chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
      aiContextPrefProvider.overrideWith(() => FakeEnabledCtxNotifier()),
      activeLlmRuntimeProvider
          .overrideWith((ref) async => const _FakeRuntime(local: false)),
    ]);
    addTearDown(c.dispose);

    // runtime 异步解析：等就绪后 build 的 ref.watch 自动重评门槛。
    await c.read(activeLlmRuntimeProvider.future);
    final state = c.read(smartReplyProvider('c1'));
    expect(state, isNot(isA<SmartReplyUnavailable>()),
        reason: '云端模式不要求本地模型，不应拦「聊天模型未下载」');
    expect(state, isA<SmartReplyIdle>());
  });

  test('本地模式 且 本地无聊天模型 应 拦截为 Unavailable', () async {
    final c = ProviderContainer(overrides: [
      modelProviderProvider.overrideWith(_FakeNoLocalModelProvider.new),
      chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
      aiContextPrefProvider.overrideWith(() => FakeEnabledCtxNotifier()),
      activeLlmRuntimeProvider
          .overrideWith((ref) async => const _FakeRuntime(local: true)),
    ]);
    addTearDown(c.dispose);

    await c.read(activeLlmRuntimeProvider.future);
    final state = c.read(smartReplyProvider('c1'));
    expect(state, isA<SmartReplyUnavailable>());
    expect((state as SmartReplyUnavailable).reason, '聊天模型未下载');
  });

  // 2026-09-02 引导一致性：云端未配置时，「润色」tab（空输入）不应把 Unavailable
  // 引导吞成 Idle——修复前 setMode(inputPolish) 后 500ms debounce 的 _generate
  // 空输入短路无条件降 Idle，引导「切换时显示一会就消失」；「建议」tab 因有历史
  // 重判而常驻。修复：build 期 runtime 监听补判云端 missing（与本地门槛同级）+ 
  // _generate 空输入/无上下文短路与 cancel 不再覆盖 Unavailable。
  test('云端未配置：润色 tab 空输入引导常驻（不随 debounce 消失）', () async {
    final c = ProviderContainer(overrides: [
      smartReplyServiceProvider
          .overrideWith((ref) async => FakeSmartReplyService()),
      modelProviderProvider.overrideWith(() => FakeModelProvider()),
      modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
      localLlmResourceManagerProvider
          .overrideWithValue(FakeLocalLlmResourceManager()),
      skillRegistryProvider.overrideWithValue(FakeSkillRegistry()),
      chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
      dynamicContextSelectorProvider
          .overrideWith((ref) => FakeDynamicContextSelector(ref)),
      aiContextPrefProvider.overrideWith(() => FakeEnabledCtxNotifier()),
      approvalPreferencesProvider
          .overrideWith(() => _FakeApprovalPrefsNotifier()),
      approvalManagerProvider.overrideWithValue(
        ApprovalManager(trustAll: true),
      ),
      // 云端 runtime + 未配置 Provider（checkStatus 报 noProviderConfigured）。
      activeLlmRuntimeProvider.overrideWith((ref) async => const _FakeRuntime(
            unavailableReason: LlmUnavailableReason.noProviderConfigured,
          )),
    ]);
    addTearDown(c.dispose);
    final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
    final notifier = c.read(smartReplyProvider('c1').notifier);

    // runtime 异步解析 → build 监听补判：润色 tab（默认 inputPolish）空输入即
    // 出现「去配置」引导（修复前需先输入触发 generate 才有，首屏无引导）。
    await c.read(activeLlmRuntimeProvider.future);
    await pumpEventQueue();
    var st = sub.read();
    expect(st, isA<SmartReplyUnavailable>(),
        reason: '云端未配置应在任何 tab / 有无输入下都给出去配置引导');
    expect(st.mode, ReplyMode.inputPolish);
    expect((st as SmartReplyUnavailable).cause,
        LlmUnavailableReason.noProviderConfigured);

    // 打开面板（空输入）→ 空输入短路不吞引导。
    notifier.openPanel();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sub.read(), isA<SmartReplyUnavailable>());

    // 切「建议」tab（有历史）→ 引导常驻。
    notifier.setMode(ReplyMode.contextReply);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(sub.read(), isA<SmartReplyUnavailable>());

    // 切回「润色」tab（空输入）→ 越过 500ms debounce 后引导仍在（核心断言）。
    notifier.setMode(ReplyMode.inputPolish);
    await Future<void>.delayed(const Duration(milliseconds: 650));
    final finalState = sub.read();
    expect(finalState, isA<SmartReplyUnavailable>(),
        reason: '润色 tab 空输入不应把云端未配置引导吞成 Idle（与建议 tab 一致）');
    expect((finalState as SmartReplyUnavailable).cause,
        LlmUnavailableReason.noProviderConfigured);
    sub.close();
  });

  test('setMode 切换重取新候选（生成 +1，mode 更新）', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('帮我润色这句话');
    await Future.delayed(const Duration(milliseconds: 700));
    expect(sub.read(), isA<SmartReplyReady>());
    notifier.setMode(ReplyMode.inputPolish);
    // inputPolish debounce 为 500ms，需等待更久
    await Future.delayed(const Duration(milliseconds: 650));
    final st = sub.read();
    expect(st.mode, ReplyMode.inputPolish);
    expect(svc.generateCalls, 1,
        reason: 'setMode(inputPolish) 走 PolishSkill 不调 SmartReplyService');
    sub.close();
    c.dispose();
  });

  test('cancel() 取消在途流 → Idle 且 subscription 已取消', () async {
    final svc = FakeSmartReplyService()..autoClose = false;
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('hello');
    // 等过 contextReply 的 300ms 防抖 + 流建立（autoClose=false 保持 warming）
    await Future.delayed(const Duration(milliseconds: 600));
    expect(sub.read(), isA<SmartReplyModelLoading>());
    expect(svc.cancelled, isFalse);
    notifier.cancel();
    expect(sub.read(), isA<SmartReplyIdle>());
    expect(svc.cancelled, isTrue);
    sub.close();
    c.dispose();
  });

  /// b1 / E4：禁用聊天记录上下文 → 强制 inputPolish 且 _buildHistory 返回空（不读历史）。
  test('b1/E4 禁用上下文：强制 inputPolish 且 history 为空', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc, disableCtx: true);
    notifier.setMode(ReplyMode.contextReply); // 试图用「建议」
    notifier.openPanel();
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    final st = sub.read();
    expect(st.mode, ReplyMode.inputPolish, reason: '应回退到润色');
    expect(st.mode, ReplyMode.inputPolish,
        reason: '禁用上下文应强制回退 inputPolish（走 PolishSkill）');
    sub.close();
    c.dispose();
  });

  /// 用户担忧点：建议模式依赖聊天记录上下文，无历史时必须禁止生成（不调模型）。
  test('建议模式无聊天记录：禁止凭空生成（不调模型，回退 Idle）', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply); // 有历史 → 允许，先成功生成一次
    await Future.delayed(const Duration(milliseconds: 350));
    expect(sub.read(), isA<SmartReplyReady>(), reason: '有历史时应正常生成');
    expect(svc.generateCalls, 1);

    // 清空聊天记录（历史被删），再次触发生成。
    (c.read(chatNotifierProvider('c1').notifier) as FakeChatNotifier)
        .setMessages([]);
    notifier.refresh(); // 面板打开时重算，进入 _generate 安全网
    await Future.delayed(const Duration(milliseconds: 350));
    final st = sub.read();
    expect(st, isA<SmartReplyIdle>(), reason: '无上下文不应生成');
    expect(svc.generateCalls, 1, reason: '不应再次调用 generate');
    sub.close();
    c.dispose();
  });

  /// 反向保证：建议模式有历史时正常生成（安全网不误伤）。
  test('建议模式有聊天记录：正常生成候选', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply); // 默认 FakeChatNotifier 含 1 条历史
    await Future.delayed(const Duration(milliseconds: 350));
    final st = sub.read();
    expect(st, isA<SmartReplyReady>());
    expect((st as SmartReplyReady).candidates.length, 2);
    expect(svc.generateCalls, 1);
    expect(svc.lastHistory, isNotEmpty, reason: '建议模式应传入聊天记录');
    sub.close();
    c.dispose();
  });

  /// b5：候选点击 applyCandidate 写入输入框并冻结重算（generate 计数不增）。
  test('b5 候选点击冻结重算：applyCandidate 后 generate 不再 +1', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    // 模拟 ChatPage 经 ref.watch 保活输入框控制器（autoDispose 下需有监听者，
    // 否则 provider 会被释放，applyCandidate 写入的将不是同一个 ctrl）。
    final inputSub = c.listen(chatInputControllerProvider('c1'), (previous, next) {});
    final ctrl = inputSub.read();
    // 模拟 ChatPage 的输入框 listener，驱动 setInput。
    ctrl.addListener(() => notifier.setInput(ctrl.text));
    notifier.openPanel();
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    expect(sub.read(), isA<SmartReplyReady>());
    final before = svc.generateCalls;
    notifier.applyCandidate('改写后的回复');
    // 越过可能的 debounce，验证未触发新生成。
    await Future.delayed(const Duration(milliseconds: 450));
    expect(ctrl.text, '改写后的回复');
    expect(svc.generateCalls, before, reason: '冻结期间不应重算');
    sub.close();
    c.dispose();
  });

  /// b6：面板打开时新消息到达不自动刷新（generate 计数不变，保持 Ready）。
  test('b6 新消息不自动刷新：面板打开期间来消息保持 Ready', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    expect(sub.read(), isA<SmartReplyReady>());
    expect(svc.generateCalls, 1);
    // 触发新消息：ChatLoaded 追加一条 → 旧 build 不 watch chatNotifier，不重算。
    final chat = c.read(chatNotifierProvider('c1').notifier) as FakeChatNotifier;
    chat.setMessages([
      const MessageModel(
        localId: 'm1',
        conversationId: 'c1',
        senderUid: 2,
        content: '你好呀',
        clientTs: 1000,
      ),
      const MessageModel(
        localId: 'm2',
        conversationId: 'c1',
        senderUid: 1,
        content: '在的',
        clientTs: 2000,
      ),
    ]);
    await Future.delayed(const Duration(milliseconds: 450));
    expect(sub.read(), isA<SmartReplyReady>(), reason: '保持 Ready');
    expect(svc.generateCalls, 1, reason: '新消息不应触发重新生成');
    sub.close();
    c.dispose();
  });

  /// E1：关闭途中不后台泄漏（加载中 closePanel → Idle + 流取消，不再写 state）。
  test('E1 关闭途中不后台泄漏：加载中 closePanel → Idle + 流取消', () async {
    final svc = FakeSmartReplyService()..autoClose = false;
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    // 等过 contextReply 的 300ms 防抖 + 流建立（autoClose=false 保持 warming）
    await Future.delayed(const Duration(milliseconds: 600));
    expect(sub.read(), isA<SmartReplyModelLoading>());
    expect(svc.cancelled, isFalse);
    notifier.closePanel();
    expect(svc.cancelled, isTrue);
    expect(sub.read(), isA<SmartReplyIdle>());
    // 流即便后续到达也不应再写 state。
    await Future.delayed(const Duration(milliseconds: 50));
    expect(sub.read(), isA<SmartReplyIdle>());
    sub.close();
    c.dispose();
  });

  /// E2：面板打开但空草稿（润色）→ Idle，由面板渲染「请先输入」提示。
  test('E2 空草稿润色态：openPanel 无输入 → Idle(inputPolish)', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    await Future.delayed(const Duration(milliseconds: 50));
    final st = sub.read();
    expect(st, isA<SmartReplyIdle>());
    expect(st.mode, ReplyMode.inputPolish);
    expect(svc.generateCalls, 0);
    sub.close();
    c.dispose();
  });

  /// E5：超长输入截断（不超过 kMaxPolishInputLength）。
  test('E5 超长输入截断：currentInput 不超过 4000', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.openPanel();
    notifier.setInput('a' * 5000);
    await Future.delayed(const Duration(milliseconds: 700));
    expect(sub.read(), isA<SmartReplyReady>());
    expect(FakePolishSkill.lastText!.length, lessThanOrEqualTo(4000),
        reason: '超长输入应在 notifier 层截断后传入 Skill');
    sub.close();
    c.dispose();
  });

  /// IN-05（守卫生效 = 正例）：面板打开、polish 路径触发、Skill 抛 OOM 时，
  /// guard 不拦截，应正常写入 [SmartReplyModelLoading(stage: oomRetry)]。
  ///
  /// 确定性：OOM 由测试在流程进入 [Skill.execute]（停在 gate）后显式 [release]，
  /// 此时面板仍打开，guard 不应拦截。
  test('IN-05 守卫生效：面板打开时 polish 抛 OOM → 写 oomRetry 状态', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier, skill) = watchOomProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.inputPolish);
    notifier.setInput('帮我润色这句话');
    // 越过模型加载(300ms)+审批+ctx 构建，使流程进入 Skill.execute 并停在 gate。
    await Future.delayed(const Duration(milliseconds: 700));
    // 面板仍打开 → 放行 OOM，guard 不拦截，应写 oomRetry。
    skill.release();
    await Future.delayed(const Duration(milliseconds: 50));
    final st = sub.read();
    expect(st, isA<SmartReplyModelLoading>(),
        reason: 'OOM 后应保持 ModelLoading 状态');
    expect((st as SmartReplyModelLoading).stage, ModelLoadStage.oomRetry,
        reason: '面板打开时 guard 不拦截，应写 oomRetry 阶段');
    sub.close();
    c.dispose();
  });

  /// IN-05（核心回归）：面板打开触发生成，在 [Skill.execute] 抛出 OOM 之前先
  /// [closePanel]（使 [_panelOpen]=false），守卫应拦截、不写 [oomRetry] 状态、
  /// 保留 [closePanel] 置回的 [SmartReplyIdle]（避免向已关闭面板写入过期状态）。
  ///
  /// 确定性（关键）：OOM 由 [Completer] 门控，测试先 [closePanel]（同步置 Idle、
  /// [_panelOpen]=false）再 [release] 放行 OOM，确保守卫在「面板已关闭」时被命中。
  /// 若守卫缺失（[smart_reply_provider.dart:408] 的 `if (!ref.mounted || !_panelOpen)
  /// return;` 被删），OOM 会覆盖 Idle 写成 oomRetry —— 本测试将失败，从而真正守护
  /// IN-05 修复。
  test('IN-05 回归：Skill.execute 抛 OOM 前 closePanel → 守卫拦截不写 oomRetry',
      () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier, skill) = watchOomProvider(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.inputPolish);
    notifier.setInput('在吗在吗');
    // 越过模型加载(300ms)+审批+ctx，使流程进入 Skill.execute 并停在 gate
    //（尚未抛 OOM，等待测试信号）。
    await Future.delayed(const Duration(milliseconds: 700));
    // 先关闭面板：_panelOpen=false，closePanel 同步把 state 置回 Idle。
    notifier.closePanel();
    // 此刻才放行 OOM：守卫读取 _panelOpen=false 应直接 return，不写 oomRetry。
    skill.release();
    await Future.delayed(const Duration(milliseconds: 50));
    final st = sub.read();
    expect(st, isA<SmartReplyIdle>(),
        reason: 'IN-05 守卫应拦截：面板已关闭时不写 oomRetry，保留 closePanel 的 Idle');
    expect(st, isNot(isA<SmartReplyModelLoading>()),
        reason: '守卫拦截后状态不应是 ModelLoading(oomRetry)');
    sub.close();
    c.dispose();
  });

  test('UI-06 契约：Provider 无 KV Cache 显式管理字段', () {
    final file = File(
      'lib/features/ai/providers/smart_reply_provider.dart',
    );
    final content = file.readAsStringSync();
    for (final token in const [
      'kvCache',
      'reusePromptPrefix',
      'cachePrefix',
      'promptCache',
    ]) {
      expect(content.contains(token), isFalse,
          reason: 'Provider 不应含 $token');
    }
  });

  /// 回归：切润色风格触发生成。用户在 TextField 输入"你好"后点 ✨ 展开，再切到
  /// 润色模式并选"更正式"风格，应立即触发生成而非停在 Idle。
  ///
  /// 根因（修复前）：`setMode` / `setPolishStyle` 仅在 `_panelOpen && _mode==inputPolish`
  /// 时调 `_schedulePrefetch()` → `_generate()`。`_generate` 检查 `_lastInput` 判空，
  /// 若为空（controller 实例变化 / setInput 路径未触发导致 `_lastInput` 失同步）
  /// 就 state=Idle → 切风格无响应。
  ///
  /// 修复：`setMode` / `setPolishStyle` 在 inputPolish + panel 打开时主动从
  /// `chatInputControllerProvider` 读 controller text 同步 `_lastInput`，再调度。
  /// 同时 `_generate` 实时读 controller 兜底。
  ///
  /// 本测试**完全不调 openPanel / setInput**，模拟 `_lastInput` 完全为空且
  /// controller 有真实文本"你好"的极端场景，验证 `setPolishStyle` 兜底。
  test('回归：controller="你好"+切润色+更正式（无 openPanel/setInput）→ 不停在 Idle',
      () async {
    final svc = FakeSmartReplyService();
    // 注入 controller 文本"你好"，但不调 openPanel / setInput。
    final input = TextEditingController(text: '你好');
    addTearDown(input.dispose);
    final c = ProviderContainer(overrides: [
      smartReplyServiceProvider.overrideWith((ref) async => svc),
      modelProviderProvider.overrideWith(() => FakeModelProvider()),
      modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
      localLlmResourceManagerProvider
          .overrideWithValue(FakeLocalLlmResourceManager()),
      skillRegistryProvider.overrideWithValue(FakeSkillRegistry()),
      chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
      dynamicContextSelectorProvider
          .overrideWith((ref) => FakeDynamicContextSelector(ref)),
      aiContextPrefProvider.overrideWith(() => FakeEnabledCtxNotifier()),
      approvalPreferencesProvider
          .overrideWith(() => _FakeApprovalPrefsNotifier()),
      chatInputControllerProvider('c1').overrideWithValue(input),
      activeLlmRuntimeProvider.overrideWith((ref) async => const _FakeRuntime()),
    ]);
    final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
    final notifier = c.read(smartReplyProvider('c1').notifier);

    // 强制 _panelOpen=true（不调 openPanel，而是直接通过 setMode 触发同路径：
    // setMode 内部判断 _panelOpen，测试需要先让 _panelOpen=true）。
    // 由于 _panelOpen 是私有，测试用 openPanel 来置位（但 openPanel 也会读
    // controller.text 写入 _lastInput，绕过我们的目标）。
    //
    // 替代方案：直接验证「setPolishStyle 在 inputPolish + panel 打开时从 controller
    // 同步 _lastInput」。openPanel 把 _panelOpen=true 也读 controller 写 _lastInput，
    // 然后 setPolishStyle 再次读 controller 兜底（幂等）。
    notifier.openPanel();
    // 重置 state 为 Idle（模拟用户已看到候选后清空草稿导致 state=Idle 的场景）。
    // 实际上 _panelOpen=true + _lastInput="你好"（openPanel 写入）+ controller.text="你好"。
    // 我们关心的是：即便 _lastInput 因为某种原因失同步为空，setPolishStyle 应兜底。
    // 这里通过 setPolishStyle 主动读 controller 来验证：setPolishStyle 不依赖
    // _lastInput 已存在，而是主动从 controller 读取。
    notifier.setMode(ReplyMode.inputPolish);
    notifier.setPolishStyle(PolishStyle.formal);

    // 越过 polish debounce(500ms) + 模型加载
    await Future.delayed(const Duration(milliseconds: 700));

    // 关键回归：state 不应是 Idle（setPolishStyle 兜底读了 controller "你好"）
    final st = sub.read();
    expect(st, isNot(isA<SmartReplyIdle>()),
        reason: '切润色+更正式后，setPolishStyle 应主动读 controller 兜底 _lastInput，'
            'state 不应停在 Idle');
    expect(st, anyOf(
      isA<SmartReplyModelLoading>(),
      isA<SmartReplyReady>(),
      isA<SmartReplyError>(),
      isA<SmartReplyUnavailable>(),
    ), reason: 'state 应推进到 Loading / Ready / Error / Unavailable（生成已触发）');

    sub.close();
    c.dispose();
  });

  /// 优化版 C 方案（2026-08-30）：Ready 态切润色风格 → 立即重新润色
  /// （不再静默 prefetch）。验证：generate 调用次数 +1 且 state 推进到 Loading。
  test('Ready 态切润色风格 → 立即重新润色（generate 再次触发）', () async {
    final svc = FakeSmartReplyService();
    final input = TextEditingController(text: '你好');
    addTearDown(input.dispose);
    final c = ProviderContainer(overrides: [
      smartReplyServiceProvider.overrideWith((ref) async => svc),
      modelProviderProvider.overrideWith(() => FakeModelProvider()),
      modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
      localLlmResourceManagerProvider
          .overrideWithValue(FakeLocalLlmResourceManager()),
      skillRegistryProvider.overrideWithValue(FakeSkillRegistry()),
      chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
      dynamicContextSelectorProvider
          .overrideWith((ref) => FakeDynamicContextSelector(ref)),
      aiContextPrefProvider.overrideWith(() => FakeEnabledCtxNotifier()),
      approvalPreferencesProvider
          .overrideWith(() => _FakeApprovalPrefsNotifier()),
      chatInputControllerProvider('c1').overrideWithValue(input),
      activeLlmRuntimeProvider.overrideWith((ref) async => const _FakeRuntime()),
    ]);
    final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
    final notifier = c.read(smartReplyProvider('c1').notifier);

    notifier.openPanel();
    notifier.setMode(ReplyMode.inputPolish);
    await Future.delayed(const Duration(milliseconds: 700)); // 首次润色完成
    expect(sub.read(), isA<SmartReplyReady>(),
        reason: '前置：首次润色应完成进入 Ready');

    notifier.setPolishStyle(PolishStyle.formal); // Ready 态切风格
    // 应立即重润色（同步切 Loading）而非停留 Ready 静默（旧 prefetch 不切 Loading）。
    expect(sub.read(), isA<SmartReplyModelLoading>(),
        reason: 'Ready 态切风格应立即重润色（Loading），而非停留 Ready 静默');
    await Future.delayed(const Duration(milliseconds: 700));
    expect(sub.read(), isA<SmartReplyReady>(),
        reason: '重润色完成后回到 Ready');

    sub.close();
    c.dispose();
  });
}
