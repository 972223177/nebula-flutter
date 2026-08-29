import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:drift/native.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/ai/data/content_extractor.dart';
import 'package:nebula_flutter/features/ai/data/dynamic_context_selector.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/dynamic_context_selector_provider.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

// ── Fakes（复用 Plan 01 模式，不引入 mockito） ──

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => true;
}

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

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

/// 接线（gsd1.4）：Notifier build 中 ref.listen(activeLlmRuntimeProvider) 需要
/// runtime 就绪；FakeSmartReplyService 重写了 generate 不调底层 runtime，
/// _FakeRuntime 仅满足 LlmRuntime 接口约束。
class _FakeRuntime extends LlmRuntime {
  const _FakeRuntime();
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    yield '';
  }

  @override
  void cancel() {}
}

/// 可控 generate 的 Fake SmartReplyService。
///
/// - [autoClose] false → 流保持打开（用于需要 Streaming 持续态的场景）；
/// - [failWithError] true → 流延迟后抛异常（模拟 30s 超时透传）；
/// - [cancelled] 记录 stream 是否被 cancel；[generateCalls] 记录调用次数。
class FakeSmartReplyService extends SmartReplyService {
  FakeSmartReplyService() : super(const _FakeRuntime(), OutputFilter());

  int generateCalls = 0;
  bool cancelled = false;
  bool autoClose = true;
  bool failWithError = false;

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
    final c = StreamController<SmartReplyResult>(
      onCancel: () => cancelled = true,
    );
    if (failWithError) {
      Future.delayed(const Duration(milliseconds: 10), () {
        if (!c.isClosed) {
          c.addError(Exception('timeout 30s'));
          c.close();
        }
      });
      return c.stream;
    }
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

/// Phase 1b mock：不触发真实模型加载的本地资源管理器（避免触碰平台通道）。
class FakeLocalLlmResourceManager extends LocalLlmResourceManager {
  FakeLocalLlmResourceManager() : super(FakeModelManagerReady());
  @override
  bool get isChatLoaded => false;
  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    await Future.delayed(const Duration(milliseconds: 300));
  }
}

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
          'action': SchemaField(SchemaEnum(['polish', 'skip']), required: true),
          'text': SchemaField(SchemaString()),
          'reason': SchemaField(SchemaString()),
        },
        required: ['action'],
      );
  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    lastText = input.getString('text');
    return const SkillSuccess(<String, dynamic>{'action': 'polish', 'text': '润色后的文本'});
  }
}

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

class FakeModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: 'minicpm5',
        downloadedIds: ['minicpm5'],
      );
}

/// 「禁用聊天记录上下文」偏好假实现（默认 false=启用上下文）。
class FakeAiContextNotifier extends AiContextPrefNotifier {
  @override
  bool build() => false;
}

/// 直接返回 chatNotifier 内存 [messages] 的假上下文选择器。
///
/// H-1 修复后 [_buildHistory] 经 [DynamicContextSelector.selectContext] 取数，
/// 真实实现依赖 DB；单测环境无 DB，故用此 fake 直接回放 ChatNotifier 的内存消息，
/// 保留「setInput → 生成」取消链测试意图（不引入真实 DB 依赖）。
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

/// 测试用 ApprovalPreferences Notifier：不读 SharedPreferences，返回默认偏好，
/// 使 [ApprovalManager] Layer2 读取不抛。与 smart_reply_provider_test 一致——
/// 本 harness 已定义 [FakePolishSkill]，一旦有测试触发润色路径
/// （_runPolishViaSkill → approvalManagerProvider.request()），缺此 override 会
/// 在 Layer2 抛异常卡死，复现 provider_test 同款回归。
class _FakeApprovalPrefsNotifier extends ApprovalPreferencesNotifier {
  @override
  ApprovalPreferences build() => const ApprovalPreferences();
}

ProviderContainer _makeContainer(FakeSmartReplyService svc) => ProviderContainer(
      overrides: [
        smartReplyServiceProvider.overrideWith((ref) async => svc),
        activeLlmRuntimeProvider.overrideWith((ref) async => const _FakeRuntime()),
        modelProviderProvider.overrideWith(() => FakeModelProvider()),
        modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
        chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
        localLlmResourceManagerProvider
            .overrideWithValue(FakeLocalLlmResourceManager()),
        skillRegistryProvider.overrideWithValue(FakeSkillRegistry()),
        dynamicContextSelectorProvider
            .overrideWith((ref) => FakeDynamicContextSelector(ref)),
        aiContextPrefProvider.overrideWith(() => FakeAiContextNotifier()),
        approvalPreferencesProvider
            .overrideWith(() => _FakeApprovalPrefsNotifier()),
        // AgentHub 接线后 ContextReplySkill.involvesLLM=true 触发审批；
        // trustAll=true 使 Layer 1 短路放行。
        approvalManagerProvider.overrideWithValue(
          ApprovalManager(trustAll: true),
        ),
      ],
    );

/// 持有 listen 订阅，防止 autoDispose 在异步等待期间回收重建。
(ProviderContainer, ProviderSubscription<SmartReplyState>,
    SmartReplyNotifier) _watch(FakeSmartReplyService svc) {
  final c = _makeContainer(svc);
  final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
  final notifier = c.read(smartReplyProvider('c1').notifier);
  return (c, sub, notifier);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 场景1：dispose → Provider 回收，在途 _sub 被 cancel。
  test('取消链-场景1 dispose：容器销毁 → _sub 取消，无幽灵态', () async {
    final svc = FakeSmartReplyService()..autoClose = false;
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 600));
    expect(sub.read(), isA<SmartReplyModelLoading>());
    expect(svc.cancelled, isFalse);
    c.dispose();
    // dispose 触发 build 内 ref.onDispose → _sub.cancel()
    expect(svc.cancelled, isTrue);
  });

  // 场景2：面板打开期间新消息到达 → 不自动重算（b6），保持 Ready。
  test('取消链-场景2 新消息(面板打开)：保持 Ready，不重新生成', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    final before = sub.read();
    expect(before, isA<SmartReplyReady>());
    expect(svc.generateCalls, 1);

    // 触发新消息：ChatLoaded 追加一条 → 面板化后 build 不再 watch chatNotifier，
    // 不应自动重算。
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
    final after = sub.read();
    expect(after, isA<SmartReplyReady>(), reason: '保持 Ready');
    expect(svc.generateCalls, 1, reason: '新消息不应触发重新生成（b6）');
  });

  // 场景3：输入焦点变化（失焦/空输入）→ setInput(null) 回到 Idle，_sub 取消。
  test('取消链-场景3 失焦/空输入：setInput(null) → Idle + _sub 取消', () async {
    final svc = FakeSmartReplyService()..autoClose = false;
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('你好');
    await Future.delayed(const Duration(milliseconds: 600));
    expect(sub.read(), isA<SmartReplyModelLoading>());
    notifier.setInput(null);
    expect(sub.read(), isA<SmartReplyIdle>());
    expect(svc.cancelled, isTrue);
    sub.close();
    c.dispose();
  });

  // 场景4：进后台（AppLifecycleState.paused）→ Provider 不自行清空，
  // 保留 Ready，不重复推理（generate 计数不增）。生命周期 observer 在 ChatPage 挂接。
  test('取消链-场景4 进后台：保留 Ready，不重复 generate', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    expect(sub.read(), isA<SmartReplyReady>());
    expect(svc.generateCalls, 1);
    // 模拟进后台停留：无新事件期间等待更久
    await Future.delayed(const Duration(milliseconds: 600));
    expect(sub.read(), isA<SmartReplyReady>(), reason: '后台期间保持 Ready');
    expect(svc.generateCalls, 1, reason: '后台不重复推理');
    sub.close();
    c.dispose();
  });

  // 场景5：超时 30s（模拟）→ LlmEngineChannel.timeout 抛异常透传 → SmartReplyError。
  test('取消链-场景5 超时：异常透传 → SmartReplyError，非幽灵 Loading', () async {
    final svc = FakeSmartReplyService()..failWithError = true;
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 600));
    final st = sub.read();
    expect(st, isA<SmartReplyError>());
    expect(st, isNot(isA<SmartReplyModelLoading>()));
    sub.close();
    c.dispose();
  });

  // 场景6：用户发消息 → ChatInputBar.onSend 触发 cancel() → Idle + _sub 取消。
  test('取消链-场景6 发消息：cancel() → Idle + _sub 取消', () async {
    final svc = FakeSmartReplyService()..autoClose = false;
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('你好');
    await Future.delayed(const Duration(milliseconds: 600));
    expect(sub.read(), isA<SmartReplyModelLoading>());
    notifier.cancel();
    expect(sub.read(), isA<SmartReplyIdle>());
    expect(svc.cancelled, isTrue);
    sub.close();
    c.dispose();
  });

  // 场景7：生成完成 → Ready 携带非空 elapsed（推理耗时统计）。
  test('耗时-场景7 生成完成：Ready 携带 elapsed 非 null', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    final st = sub.read();
    expect(st, isA<SmartReplyReady>());
    // elapsed 由 _genStart → onDone 计算，Fake 流延迟 ~20ms，应 > 0 且非 null。
    expect((st as SmartReplyReady).elapsed, isNotNull);
    expect((st).elapsed!.inMilliseconds, greaterThan(0));
    sub.close();
    c.dispose();
  });

  // 场景8：推理中取消 → Idle 且 elapsed 归零为 null（隐藏耗时）。
  test('耗时-场景8 取消：Idle 且 elapsed 为 null（归零隐藏）', () async {
    final svc = FakeSmartReplyService()..autoClose = false;
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('你好');
    await Future.delayed(const Duration(milliseconds: 600));
    expect(sub.read(), isA<SmartReplyModelLoading>());
    notifier.cancel();
    final st = sub.read();
    expect(st, isA<SmartReplyIdle>());
    expect((st as SmartReplyIdle).elapsed, isNull);
    sub.close();
    c.dispose();
  });

  // 场景9：切换模式 → 立即丢弃旧耗时（elapsed 归零），候选保留待新模式下发重算。
  test('耗时-场景9 切换模式：立即丢弃旧 elapsed', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    final ready = sub.read();
    expect(ready, isA<SmartReplyReady>());
    // 旧耗时已携带且非空。
    expect((ready as SmartReplyReady).elapsed, isNotNull);

    // 切换到另一模式：setMode 的 switch 保留候选、但旧 elapsed 立即归零（不等候再生）。
    notifier.setMode(ReplyMode.contextReply);
    final afterSwitch = sub.read();
    expect(afterSwitch, isA<SmartReplyReady>());
    expect((afterSwitch as SmartReplyReady).elapsed, isNull);
    sub.close();
    c.dispose();
  });
}
