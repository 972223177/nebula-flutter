import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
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
import 'package:nebula_flutter/features/ai/providers/dynamic_context_selector_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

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

/// 可控 generate 的 Fake SmartReplyService：记录调用次数 / 历史 / 取消标志。
class FakeSmartReplyService extends SmartReplyService {
  FakeSmartReplyService() : super(FakeModelManagerReady(), OutputFilter());

  int generateCalls = 0;
  bool cancelled = false;
  bool autoClose = true;
  List<LlamaChatMessage>? lastHistory;

  final List<SmartReplyCandidate> candidates = const [
    SmartReplyCandidate(text: '回复一', index: 0),
    SmartReplyCandidate(text: '回复二', index: 1),
  ];

  @override
  Stream<List<SmartReplyCandidate>> generate({
    required ReplyMode mode,
    required List<LlamaChatMessage> history,
    String? currentInput,
    PolishStyle? polishStyle,
    required String conversationId,
  }) {
    generateCalls++;
    lastHistory = history;
    final c = StreamController<List<SmartReplyCandidate>>(
      onCancel: () => cancelled = true,
    );
    Future.delayed(const Duration(milliseconds: 10), () {
      if (!c.isClosed) c.add(candidates);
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
    MessageModel(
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

// ── 测试辅助 ──

ProviderContainer _makeContainer(FakeSmartReplyService svc) => ProviderContainer(
      overrides: [
        smartReplyServiceProvider.overrideWithValue(svc),
        modelProviderProvider.overrideWith(() => FakeModelProvider()),
        modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
        chatNotifierProvider('c1').overrideWith(() => FakeChatNotifier('c1')),
        dynamicContextSelectorProvider
            .overrideWith((ref) => FakeDynamicContextSelector(ref)),
      ],
    );

void main() {
  test('空输入短路：build 不触发 generate', () {
    final svc = FakeSmartReplyService();
    final c = _makeContainer(svc);
    expect(c.read(smartReplyProvider('c1')), isA<SmartReplyIdle>());
    expect(svc.generateCalls, 0);
    c.dispose();
  });

  /// 持有 listen 订阅，保证 autoDispose Provider 在异步等待期间不被回收
  /// （[container.read] 仅临时持有 listener，无引用后会被 autoDispose 回收重建）。
  (ProviderContainer, ProviderSubscription<SmartReplyState>,
      SmartReplyNotifier) watchProvider(FakeSmartReplyService svc) {
    final c = _makeContainer(svc);
    final sub = c.listen(smartReplyProvider('c1'), (_, _) {});
    final notifier = c.read(smartReplyProvider('c1').notifier);
    return (c, sub, notifier);
  }

  test('setInput 非空 → Loading → Streaming → Ready，generate 调用 1 次',
      () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.setInput('在吗，最近怎么样');
    // 越过 debounce(300ms) + 流发射(10ms) + 关闭(10ms)
    await Future.delayed(const Duration(milliseconds: 450));
    final st = sub.read();
    expect(st, isA<SmartReplyReady>());
    expect((st as SmartReplyReady).candidates.length, 2);
    expect(svc.generateCalls, 1);
    // UI-06 契约：每次传入完整 history（非空）
    expect(svc.lastHistory, isNotEmpty);
    sub.close();
    c.dispose();
  });

  test('setMode 切换重取新候选（generate 调用次数 +1，mode 更新）', () async {
    final svc = FakeSmartReplyService();
    final (c, sub, notifier) = watchProvider(svc);
    notifier.setInput('帮我润色这句话');
    await Future.delayed(const Duration(milliseconds: 450));
    expect(sub.read(), isA<SmartReplyReady>());
    notifier.setMode(ReplyMode.inputPolish);
    // inputPolish debounce 为 500ms，需等待更久
    await Future.delayed(const Duration(milliseconds: 650));
    final st = sub.read();
    expect(st.mode, ReplyMode.inputPolish);
    expect(svc.generateCalls, 2);
    sub.close();
    c.dispose();
  });

  test('cancel() 取消在途流 → Idle 且 subscription 已取消', () async {
    final svc = FakeSmartReplyService()..autoClose = false;
    final (c, sub, notifier) = watchProvider(svc);
    notifier.setInput('hello');
    await Future.delayed(const Duration(milliseconds: 350));
    expect(sub.read(), isA<SmartReplyStreaming>());
    expect(svc.cancelled, isFalse);
    notifier.cancel();
    expect(sub.read(), isA<SmartReplyIdle>());
    expect(svc.cancelled, isTrue);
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
}
