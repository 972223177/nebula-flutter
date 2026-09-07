import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/oom_monitor_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_panel.dart';
import 'package:nebula_flutter/core/widgets/nebula_chat_banner.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/entrance.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/chat/ui/chat_input_bar.dart';
import 'package:nebula_flutter/features/chat/ui/chat_page.dart';
import 'package:nebula_flutter/features/chat/ui/message_bubble.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

// ── Fakes ──

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => true;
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

/// 监控状态恒为 Safe（NebulaChatBanner OOM 类型不渲染），且禁用周期轮询，
/// 避免测试环境产生无主 Timer（pending timer 泄漏）。
class FakeOomMonitor extends OomMonitor {
  FakeOomMonitor() : super(FakeDetector(), startPolling: false);
}

/// 固定返回指定 state 的假 SmartReplyNotifier（验证 ChatPage 集成行为）。
class FakeSmartReplyNotifier extends SmartReplyNotifier {
  FakeSmartReplyNotifier(this._forced, super.conversationId);

  final SmartReplyState _forced;

  /// 记录 cancel() 是否被调用（UI-05 取消链验证），避免 dispose 期间写 state
  /// 触发已卸载 element 的 defunct 断言（debug 专属，release 无影响）。
  bool cancelCalled = false;

  @override
  SmartReplyState build() => _forced;

  @override
  void cancel({bool resetState = true}) => cancelCalled = true;
}

/// 假 AiContextPref：默认启用上下文（false），避免 _CompactModeSwitch 级联到
/// AppInit / SharedPreferences 初始化。
class FakeAiContextPrefNotifier extends AiContextPrefNotifier {
  @override
  bool build() => false;
}

/// 可变 state 的假 SmartReplyNotifier：openPanel 时把 state 改为 [SmartReplyReady]
/// （模拟"输入文字 → 生成候选"），用于验证 ChatPage 展开面板后 panel 保持可见、
/// 不被输入框失焦竞态立即收起。
class MutableSmartReplyNotifier extends SmartReplyNotifier {
  MutableSmartReplyNotifier(super.conversationId);

  @override
  SmartReplyState build() => const SmartReplyIdle(ReplyMode.inputPolish);

  @override
  void openPanel() {
    // 模拟真实 openPanel 后状态进入 Ready（有候选可展示），触发 panel 内容渲染。
    state = const SmartReplyReady(
      [SmartReplyCandidate(text: '好的，下午3点见', index: 0)],
      ReplyMode.inputPolish,
    );
  }
}

/// 已就绪的 ModelProvider（aiEnabled=true，已下载 chat 模型）。
class FakeModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: 'minicpm5',
        downloadedIds: ['minicpm5'],
      );
}

class FakeChatNotifier extends ChatNotifier {
  FakeChatNotifier(super.conversationId);

  @override
  ChatState scopedBuild() => ChatLoaded(
        conversationId: conversationId,
        displayTitle: '测试会话',
        messages: const [],
        currentUserId: 1,
      );

  /// 覆写为空操作，避免测试环境触达真实后端。
  @override
  Future<void> sendMessage(String content) async {}
}

/// 可控 ChatLoaded 状态的假 notifier（验证分页加载/错误 UI）。
class FakeChatNotifierPaging extends ChatNotifier {
  FakeChatNotifierPaging(super.conversationId, this._state);

  final ChatState _state;
  bool loadMoreCalled = false;

  @override
  ChatState scopedBuild() => _state;

  @override
  Future<void> loadMore() async {
    loadMoreCalled = true;
  }
}

const _kConvId = 'c1';

/// 生成 [n] 条已发送假消息，用于把反向列表撑到可滚动（触发分页滚动测试）。
List<MessageModel> _fakeMessages(int n) => List.generate(
      n,
      (i) => MessageModel(
        localId: 'm$i',
        conversationId: _kConvId,
        senderUid: i.isEven ? 1 : 2,
        content: '消息内容 $i',
        status: MessageStatus.sent,
        clientTs: 1000 + i,
        serverTs: 1000 + i,
      ),
    );

/// 用可控 SmartReplyState 构建 ChatPage（返回 (container, widget) 以便读取终态）。
(ProviderContainer, Widget) _build(
  SmartReplyState smartReplyState, {
  TextEditingController? inputController,
  ChatNotifier Function()? chatNotifierFactory,
  SmartReplyNotifier Function(String)? smartReplyNotifierBuilder,
}) {
  final container = ProviderContainer(overrides: [
    chatNotifierProvider(_kConvId).overrideWith(
      chatNotifierFactory ?? () => FakeChatNotifier(_kConvId),
    ),
    smartReplyProvider.overrideWith2(
      smartReplyNotifierBuilder ??
          (id) => FakeSmartReplyNotifier(smartReplyState, id),
    ),
    modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
    modelProviderProvider.overrideWith(() => FakeModelProvider()),
    oomMonitorProvider.overrideWithValue(FakeOomMonitor()),
    aiContextPrefProvider.overrideWith(() => FakeAiContextPrefNotifier()),
    if (inputController != null)
      chatInputControllerProvider(_kConvId).overrideWithValue(inputController),
  ]);
  final widget = UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: AppTheme.dark,
      home: const ChatPage(conversationId: _kConvId),
    ),
  );
  return (container, widget);
}

void main() {
  testWidgets('ChatPage 应可导入', (tester) async {
    expect(const ChatPage(conversationId: 'test'), isA<ChatPage>());
  });

  testWidgets('集成：ChatInputBar + AI 图标均在树（内联栏已移除，OOM Safe 无横幅）',
      (tester) async {
    final (container, widget) = _build(
      const SmartReplyUnavailable(null),
    );
    await tester.pumpWidget(widget);
    await tester.pump();
    // OOM Safe → SizedBox.shrink，无 OOM 横幅
    expect(find.byType(NebulaChatBanner), findsNothing);
    // 面板化改造：内联 SmartReplyBar 已从聊天页移除，仅保留 ChatInputBar + AI 图标。
    expect(find.byType(ChatInputBar), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome), findsOneWidget,
        reason: '输入栏应渲染 AI 图标按钮');
    await tester.pumpAndSettle();
  });

  testWidgets('集成：Scaffold.resizeToAvoidBottomInset 为 true（键盘推挤）',
      (tester) async {
    final (container, widget) = _build(const SmartReplyUnavailable(null));
    await tester.pumpWidget(widget);
    await tester.pump();
    // 定位 ChatPage 自身的 Scaffold（避免命中其它分支/内部 Scaffold）。
    final scaffold = tester.widget<Scaffold>(
      find
          .descendant(
            of: find.byType(ChatPage),
            matching: find.byType(Scaffold),
          )
          .first,
    );
    expect(scaffold.resizeToAvoidBottomInset, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('集成：ChatInputBar 渲染 AI 图标按钮', (tester) async {
    final (container, widget) = _build(const SmartReplyUnavailable(null));
    await tester.pumpWidget(widget);
    await tester.pump();
    expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('集成：输入内容后点 AI 图标 → panel 展开且保持可见（不被失焦竞态收起）',
      (tester) async {
    final input = TextEditingController();
    final (container, widget) = _build(
      const SmartReplyIdle(ReplyMode.inputPolish),
      inputController: input,
      // openPanel → Ready（模拟生成候选），验证 panel 展开后内容可见。
      smartReplyNotifierBuilder: (id) => MutableSmartReplyNotifier(id),
    );
    await tester.pumpWidget(widget);
    await tester.pump();

    // 输入"你好"（TextField 获得焦点，键盘互斥展开前输入框有焦点）。
    await tester.enterText(find.byType(TextField), '你好');
    await tester.pump();

    // 点 AI 图标展开 panel。
    await tester.tap(find.byIcon(Icons.auto_awesome));
    // 展开 + 失焦竞态 + AnimatedSize 动画，分帧冲刷。
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // panel 展开后 AI 图标切换为 ✕（关闭态）。
    expect(find.byIcon(Icons.close), findsOneWidget,
        reason: '展开态 AI 图标应为 ✕（关闭面板图标）');
    // 候选内容渲染（MutableSmartReplyNotifier.openPanel → Ready 候选）。
    expect(find.text('好的，下午3点见'), findsOneWidget,
        reason: '展开后应显示候选内容（panel 不被失焦竞态收起）');
    // panel 容器在树中且可见（非 0 高度）。
    expect(find.byType(SmartReplyPanel), findsOneWidget);

    // 布局顺序：panel 必须在 ChatInputBar 下方（panel 占键盘位置，把输入框顶起），
    // 而非 panel 在输入框上方——否则 AIGC 标签会孤立显示在输入框上方。
    final inputBottom = tester.getBottomLeft(find.byType(ChatInputBar)).dy;
    final panelTop = tester.getTopLeft(find.byType(SmartReplyPanel)).dy;
    expect(panelTop, greaterThanOrEqualTo(inputBottom),
        reason: 'SmartReplyPanel 应在 ChatInputBar 下方（占键盘位置）');
    // panel 贴屏幕底部（占键盘位置，键盘互斥）。
    final screenBottom = tester.view.physicalSize.height /
        tester.view.devicePixelRatio;
    final panelBottom = tester.getBottomLeft(find.byType(SmartReplyPanel)).dy;
    expect((screenBottom - panelBottom).abs(), lessThan(1),
        reason: '展开后 panel 应贴屏幕底部（占键盘位置）');

    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('集成：发消息 → smartReplyProvider 回到 Idle（取消链）',
      (tester) async {
    final input = TextEditingController();
    final (container, widget) = _build(
      const SmartReplyReady(
        [SmartReplyCandidate(text: '在的吗', index: 0)],
        ReplyMode.contextReply,
      ),
      inputController: input,
    );
    await tester.pumpWidget(widget);
    await tester.pump();
    // 键入内容并经发送按钮触发 onSend
    await tester.enterText(find.byType(TextField), '你好');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    // onSend 后 ChatPage 调用 smartReplyProvider.cancel()（UI-05 取消链）。
    final notifier =
        container.read(smartReplyProvider(_kConvId).notifier) as FakeSmartReplyNotifier;
    expect(notifier.cancelCalled, isTrue,
        reason: '发消息应触发 AI 流取消');
  });

  testWidgets('分页：isLoadingMore 时顶部显示加载指示', (tester) async {
    final (container, widget) = _build(
      const SmartReplyUnavailable(null),
      chatNotifierFactory: () => FakeChatNotifierPaging(
        _kConvId,
        ChatLoaded(
          conversationId: _kConvId,
          displayTitle: '测试会话',
          messages: const [],
          currentUserId: 1,
          hasMore: true,
          isLoadingMore: true,
        ),
      ),
    );
    await tester.pumpWidget(widget);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget,
        reason: '加载历史时应显示顶部进度指示');
    expect(find.text('加载失败，点击重试'), findsNothing);
    // 列表内 CircularProgressIndicator 为无限动画，不可用 pumpAndSettle；
    // 多次 pump 冲刷 EasyRefresh 物理在 layout 时调度的零延迟 Timer。
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  });

  testWidgets('分页：loadMoreError 时顶部显示重试按钮，点击调用 loadMore',
      (tester) async {
    final notifier = FakeChatNotifierPaging(
      _kConvId,
      ChatLoaded(
        conversationId: _kConvId,
        displayTitle: '测试会话',
        messages: const [],
        currentUserId: 1,
        hasMore: true,
        loadMoreError: '加载失败',
      ),
    );
    final (container, widget) = _build(
      const SmartReplyUnavailable(null),
      chatNotifierFactory: () => notifier,
    );
    await tester.pumpWidget(widget);
    // 多次 pump 冲刷动画初始化(didChangeDependencies→_BannerEntrance 动画启动)
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('加载失败'), findsOneWidget,
        reason: '加载失败应显示顶部错误文案');
    // 回调验证：banner 在 NebulaRefreshable 内嵌套 EasyRefresh，
    // EasyRefresh 的 RenderIgnorePointer 会拦截指针事件，导致 tap 无法穿透。
    // 用 find.byType 找到回调实例直接执行，验证 onRetry 绑定正确。
    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '重试'),
    );
    button.onPressed!();
    await tester.pump();
    expect(notifier.loadMoreCalled, isTrue,
        reason: '点击重试应调用 ChatNotifier.loadMore');
    await tester.pumpAndSettle();
  });

  testWidgets('分页：滚动到顶部（更旧消息一侧）自动触发 loadMore', (tester) async {
    final notifier = FakeChatNotifierPaging(
      _kConvId,
      ChatLoaded(
        conversationId: _kConvId,
        displayTitle: '测试会话',
        // 撑满一屏以上，确保列表可滚动（maxScrollExtent > 0）。
        messages: _fakeMessages(30),
        currentUserId: 1,
        hasMore: true,
        isLoadingMore: false,
      ),
    );
    final (container, widget) = _build(
      const SmartReplyUnavailable(null),
      chatNotifierFactory: () => notifier,
    );
    await tester.pumpWidget(widget);
    // 首帧 postFrameCallback 会先滚到底部（minScrollExtent=最新消息侧）。
    await tester.pump();
    expect(notifier.loadMoreCalled, isFalse,
        reason: '打开会话停留底部时不应自动加载');

    // 定位聊天消息列表的滚动控制器（ChatLoaded 下仅此一个 ListView）。
    final listView = tester.widget<ListView>(find.byType(ListView).first);
    final controller = listView.controller!;
    // reverse:true 下顶部（更旧消息侧）为 maxScrollExtent，滚到顶触发 _onScroll。
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();

    expect(notifier.loadMoreCalled, isTrue,
        reason: '滚动到顶部应触发 ChatNotifier.loadMore');
    await tester.pumpAndSettle();
  });

  testWidgets('PERF-08 消息入场：首次渲染每条消息都包 Entrance 动画',
      (tester) async {
    final notifier = FakeChatNotifierPaging(
      _kConvId,
      ChatLoaded(
        conversationId: _kConvId,
        displayTitle: '测试会话',
        messages: _fakeMessages(3),
        currentUserId: 1,
      ),
    );
    final (container, widget) = _build(
      const SmartReplyUnavailable(null),
      chatNotifierFactory: () => notifier,
    );
    await tester.pumpWidget(widget);
    // 首帧滚底 postFrame + 入场动画，分帧冲刷。
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 每条消息首次入场都应包 Entrance（PERF-08 核心防护：只有新消息播放动画）。
    final entranceCount = tester
        .widgetList<Entrance>(find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Entrance),
        ))
        .length;
    // 消息 0/1/2 均在（reverse 列表顶部可见 3 条短消息）。
    final bubbleCount = tester
        .widgetList<MessageBubble>(find.byType(MessageBubble))
        .length;
    expect(bubbleCount, 3, reason: '3 条消息都应渲染');
    expect(entranceCount, bubbleCount,
        reason: '首次入场每条消息都应包 Entrance（含滑入动画）');
    await tester.pumpAndSettle();
  });

  ChatLoaded loadedState(List<MessageModel> msgs, {String title = '测试会话'}) =>
      ChatLoaded(
        conversationId: _kConvId,
        displayTitle: title,
        messages: msgs,
        currentUserId: 1,
      );

  testWidgets('B-2 消息到达：列表子树更新渲染新消息，AppBar 实例不重建',
      (tester) async {
    final notifier =
        FakeChatNotifierPaging(_kConvId, loadedState(_fakeMessages(3)));
    final (container, widget) = _build(
      const SmartReplyUnavailable(null),
      chatNotifierFactory: () => notifier,
    );
    await tester.pumpWidget(widget);
    // 首帧滚底 postFrame + 入场动画，分帧冲刷。
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final appBarBefore = tester.widget(find.byType(NebulaAppBar).first);

    // 模拟新消息到达：notifier state 整体替换（等价 Drift stream 推送路径的
    // ChatLoaded.copyWith 整列表替换）。
    final prev = container.read(chatNotifierProvider(_kConvId)) as ChatLoaded;
    notifier.state = prev.copyWith(messages: [
      ...prev.messages,
      const MessageModel(
        localId: 'm-new',
        conversationId: _kConvId,
        senderUid: 2,
        content: '新消息内容',
        status: MessageStatus.sent,
        clientTs: 9999,
        serverTs: 9999,
      ),
    ]);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 数据流不被窄化破坏：新消息应渲染。
    expect(find.text('新消息内容'), findsOneWidget);
    // B-2 核心断言：element 持有的 AppBar widget 实例应 identical（未重建）。
    final appBarAfter = tester.widget(find.byType(NebulaAppBar).first);
    expect(identical(appBarBefore, appBarAfter), isTrue,
        reason: '消息到达不应重建 AppBar（顶层仅 select 阶段判别符）');
  });

  testWidgets('B-2 displayTitle 变化：AppBar 重建并更新标题（正例控制）',
      (tester) async {
    final notifier =
        FakeChatNotifierPaging(_kConvId, loadedState(_fakeMessages(3)));
    final (container, widget) = _build(
      const SmartReplyUnavailable(null),
      chatNotifierFactory: () => notifier,
    );
    await tester.pumpWidget(widget);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final appBarBefore = tester.widget(find.byType(NebulaAppBar).first);
    final prev = container.read(chatNotifierProvider(_kConvId)) as ChatLoaded;
    notifier.state = prev.copyWith(displayTitle: '新标题');
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // 正例控制：title select 应命中，AppBar 重建且标题更新——防止窄化过度。
    expect(find.text('新标题'), findsOneWidget);
    final appBarAfter = tester.widget(find.byType(NebulaAppBar).first);
    expect(identical(appBarBefore, appBarAfter), isFalse,
        reason: 'displayTitle 变化应重建 AppBar（title select 命中）');
  });
}


