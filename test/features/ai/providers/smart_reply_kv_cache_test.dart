import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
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

// ── UI-06 契约说明 ──
// KV Cache 复用是 llama.cpp 内部行为：llamadart 的 GenerationParams.reusePromptPrefix
// 默认 true（见 09-RESEARCH §1.3），每次 LlamaEngine.create() 无状态调用，内部按
// prompt 前缀复用 KV Cache。SmartReplyService.generate 每次传入完整 history
// （LlamaChatMessage 列表），UI 层（SmartReplyProvider / SmartReplyBar）不参与任何
// 显式 KV Cache 管理。本文件以契约断言固化该设计。

// ── Fakes ──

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

/// AgentHub 接线后 [_ensureAgentHub] 会向 registry 注册 [ContextReplySkill]，
/// 故 [register] 必须真正存入。
class _FakeSkillRegistry extends SkillRegistry {
  final Map<String, Skill> _skills = {};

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

/// AgentHub 接线后需要的资源管理器（避免触达平台通道）。
class FakeLocalLlmResourceManager extends LocalLlmResourceManager {
  FakeLocalLlmResourceManager() : super(FakeModelManagerReady());
  @override
  bool get isChatLoaded => true;
  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {}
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

/// 记录每次 generate 的 history（验证无状态、完整上下文传入）。
class FakeSmartReplyService extends SmartReplyService {
  FakeSmartReplyService() : super(const _FakeRuntime(), OutputFilter());

  final List<List<LlamaChatMessage>> histories = [];

  final List<SmartReplyCandidate> candidates = const [
    SmartReplyCandidate(text: '回复一', index: 0),
  ];

  @override
  Stream<SmartReplyResult> generate({
    required ReplyMode mode,
    required List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
    required String conversationId,
  }) {
    histories.add(history);
    final c = StreamController<SmartReplyResult>();
    Future.delayed(const Duration(milliseconds: 10), () {
      if (!c.isClosed) {
        c.add(SmartReplyResult(candidates: candidates));
        c.close();
      }
    });
    return c.stream;
  }
}

class FakeChatNotifier extends ChatNotifier {
  FakeChatNotifier(super.conversationId);

  @override
  ChatState scopedBuild() => ChatLoaded(
        conversationId: conversationId,
        displayTitle: 't',
        messages: const [
          MessageModel(
            localId: 'm1',
            conversationId: 'c1',
            senderUid: 2,
            content: '你好呀',
            clientTs: 1000,
          ),
        ],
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

ProviderContainer _makeContainer(FakeSmartReplyService svc) => ProviderContainer(
      overrides: [
        smartReplyServiceProvider.overrideWith((ref) async => svc),
        activeLlmRuntimeProvider.overrideWith((ref) async => const _FakeRuntime()),
        modelProviderProvider.overrideWith(() => FakeModelProvider()),
        modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
        chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
        dynamicContextSelectorProvider
            .overrideWith((ref) => FakeDynamicContextSelector(ref)),
        aiContextPrefProvider.overrideWith(() => FakeAiContextNotifier()),
        // AgentHub 接线所需 override。
        skillRegistryProvider.overrideWithValue(_FakeSkillRegistry()),
        approvalManagerProvider.overrideWithValue(
          ApprovalManager(trustAll: true),
        ),
        localLlmResourceManagerProvider
            .overrideWithValue(FakeLocalLlmResourceManager()),
      ],
    );

(ProviderContainer, ProviderSubscription<SmartReplyState>,
    SmartReplyNotifier) _watch(FakeSmartReplyService svc) {
  final c = _makeContainer(svc);
  final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
  final notifier = c.read(smartReplyProvider('c1').notifier);
  return (c, sub, notifier);
}

/// 断言源码不含任何 KV Cache 显式管理标识符。
void _assertNoCacheField(String path) {
  final content = File(path).readAsStringSync();
  for (final token in const [
    'kvCache',
    'KvCache',
    'reusePromptPrefix',
    'cachePrefix',
    'promptCache',
  ]) {
    expect(content.contains(token), isFalse, reason: '$path 不应含 $token');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('UI-06 契约：SmartReplyProvider 零 KV Cache 显式管理', () {
    _assertNoCacheField(
      'lib/features/ai/providers/smart_reply_provider.dart',
    );
  });

  test('UI-06 契约：SmartReplyBar 零 KV Cache 显式管理', () {
    _assertNoCacheField('lib/features/ai/ui/smart_reply_bar.dart');
  });

  test('UI-06 契约：generate 每次传入完整 history（无状态、非增量）',
      () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    expect(sub.read(), isA<SmartReplyReady>());
    // 完整对话历史（1 条消息）全部传入，非增量 diff
    expect(svc.histories, isNotEmpty);
    expect(svc.histories.last.length, 1);
    // H-1：history 经 DynamicContextSelector 取数后转写为带说话人标签的对话记录。
    expect(svc.histories.last.first.content, contains('你好呀'));
    sub.close();
    c.dispose();
  });

  test('UI-06 契约：连续两次相同上下文均传入完整 history', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = _watch(svc);
    notifier.openPanel();
    notifier.setMode(ReplyMode.contextReply);
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 700));
    notifier.setInput('在吗');
    await Future.delayed(const Duration(milliseconds: 650));
    expect(svc.histories.length, 2, reason: '两次生成均调用');
    // 两次均传入完整 history，验证无状态 create 语义
    for (final h in svc.histories) {
      expect(h.length, 1);
      // H-1：转写后的完整对话记录（含 [对方] 标签），非增量 diff。
      expect(h.first.content, contains('你好呀'));
    }
    sub.close();
    c.dispose();
  });
}
