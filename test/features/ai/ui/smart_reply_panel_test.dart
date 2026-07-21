import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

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
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/ai/providers/dynamic_context_selector_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_panel.dart';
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

class FakeSmartReplyService extends SmartReplyService {
  FakeSmartReplyService() : super(FakeModelManagerReady(), OutputFilter());

  int generateCalls = 0;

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
    final c = StreamController<List<SmartReplyCandidate>>();
    Future.delayed(const Duration(milliseconds: 10), () {
      if (!c.isClosed) {
        c.add(candidates);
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

class FakeAiContextNotifier extends AiContextPrefNotifier {
  @override
  bool build() => false;
}

class FakeDynamicContextSelector extends DynamicContextSelector {
  final Ref _ref;

  FakeDynamicContextSelector(this._ref)
      : super(
          FakeModelManagerReady(),
          // 构造期间可能产生无害 debug 警告（未实际查询），selectContext 已重写。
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

const _kConvId = 'c1';

ProviderContainer _makeContainer() => ProviderContainer(
      overrides: [
        smartReplyServiceProvider.overrideWithValue(FakeSmartReplyService()),
        modelProviderProvider.overrideWith(() => FakeModelProvider()),
        modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
        chatNotifierProvider(_kConvId).overrideWith(() => FakeChatNotifier(_kConvId)),
        aiContextPrefProvider.overrideWith(() => FakeAiContextNotifier()),
        dynamicContextSelectorProvider
            .overrideWith((ref) => FakeDynamicContextSelector(ref)),
        chatInputControllerProvider(_kConvId).overrideWithValue(TextEditingController()),
      ],
    );

Widget _app(ProviderContainer container) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('test')),
          body: const Center(child: Text('home')),
          floatingActionButton: Builder(
            builder: (context) => FloatingActionButton(
              key: const Key('openPanel'),
              onPressed: () =>
                  showSmartReplyPanel(context, conversationId: _kConvId),
            ),
          ),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 面板测试构造多个内存库实例（FakeDynamicContextSelector 复写 selectContext 不实际查询），
  // 关闭“多次创建 AppDatabase”的 debug 警告，避免噪声。
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('打开面板(空草稿)：标题/刷新/AIGC 标识 + 请先输入提示',
      (tester) async {
    final container = _makeContainer();
    // 模拟 ChatPage 的常驻 watch，避免 autoDispose 在面板建立 watch 前回收 notifier。
    container.listen(smartReplyProvider(_kConvId), (_, _) {});
    await tester.pumpWidget(_app(container));
    await tester.tap(find.byKey(const Key('openPanel')));
    await tester.pumpAndSettle();

    // 标题与刷新按钮（关闭按钮已移除，由原生 barrier tap / 手柄甩动接管）。
    expect(find.text('AI 建议'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    // 合规标识常驻底部（注意含「AI」前缀，由 SmartReplyAiTag 渲染）。
    expect(find.text('「AI」由 AI 生成，仅供参考'), findsOneWidget);
    // E2/b9：空草稿润色态提示。
    expect(find.text('请先输入…'), findsOneWidget);

    // 点击遮罩 dismiss（原生关闭路径 #1），避免 teardown 期间卸载 notifier 触发 UnmountedRef 断言。
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
  });

  testWidgets('打开面板(有输入)：渲染候选卡片，点击填入输入框且面板保持打开',
      (tester) async {
    final container = _makeContainer();
    // 预置草稿，openPanel 以当前输入为锚点生成。
    container.read(chatInputControllerProvider(_kConvId)).text = '在吗，最近怎么样';
    container.listen(smartReplyProvider(_kConvId), (_, _) {});
    await tester.pumpWidget(_app(container));
    await tester.tap(find.byKey(const Key('openPanel')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));

    // 候选卡片渲染。
    expect(find.text('回复一'), findsOneWidget);
    // 点击候选 → 写入输入框（b5 冻结），面板保持打开（标题仍在）。
    await tester.tap(find.text('回复一'));
    await tester.pump();
    expect(container.read(chatInputControllerProvider(_kConvId)).text, '回复一');
    expect(find.text('AI 建议'), findsOneWidget);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
  });

  testWidgets('拖拽手柄渲染且面板经遮罩关闭', (tester) async {
    final container = _makeContainer();
    container.read(chatInputControllerProvider(_kConvId)).text = '在吗';
    container.listen(smartReplyProvider(_kConvId), (_, _) {});
    await tester.pumpWidget(_app(container));
    await tester.tap(find.byKey(const Key('openPanel')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('回复一'), findsOneWidget);

    // 拖拽手柄为视觉元素（showDragHandle），应渲染。
    // 注：handle 现为纯视觉（DraggableScrollableSheet 接管拖拽手势），
    // 向下拖拽关闭已移除，面板当前经遮罩（isDismissible）关闭。
    expect(find.byKey(const Key('sheet_handle')), findsOneWidget);

    // 点击面板外空白区（遮罩）→ dismiss + closePanel（原生关闭路径）。
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('回复一'), findsNothing);
    expect(find.text('AI 建议'), findsNothing);
  });

  testWidgets('点击遮罩(面板外空白区)：dismiss 面板并触发 closePanel',
      (tester) async {
    final container = _makeContainer();
    container.read(chatInputControllerProvider(_kConvId)).text = '在吗';
    container.listen(smartReplyProvider(_kConvId), (_, _) {});
    await tester.pumpWidget(_app(container));
    await tester.tap(find.byKey(const Key('openPanel')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('AI 建议'), findsOneWidget);

    // 点击面板外顶部空白区（遮罩）→ 面板收起，标题不再可见。
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('AI 建议'), findsNothing);
    expect(find.text('回复一'), findsNothing);
  });
}
