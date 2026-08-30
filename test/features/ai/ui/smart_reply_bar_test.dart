import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_bar.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';

/// 强制返回指定 state 的假 Notifier（仅测试五态映射，不触发真实生成）。
class FakeSmartReplyNotifier extends SmartReplyNotifier {
  FakeSmartReplyNotifier(this._forced, super.conversationId);

  final SmartReplyState _forced;

  @override
  SmartReplyState build() => _forced;
}

/// 固定返回 ChatLoaded（含历史）的假 ChatNotifier，避免触发真实 auth/AppInit 链。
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

/// 「禁用聊天记录上下文」偏好假实现（默认 false=启用上下文）。
class FakeAiContextNotifier extends AiContextPrefNotifier {
  FakeAiContextNotifier([this._value = false]);
  final bool _value;
  @override
  bool build() => _value;
}

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

/// embedding 未就绪的 ModelManager（用于语义降级提示测试）。
class FakeModelManagerNoEmbed extends ModelManager {
  FakeModelManagerNoEmbed()
      : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  final ValueNotifier<ModelLoadStatus> _st =
      ValueNotifier(const ModelLoadStatusReady());

  @override
  ValueNotifier<ModelLoadStatus> get status => _st;

  @override
  String? get loadedModelId => 'minicpm5';

  @override
  bool get isReady => true;

  @override
  bool get embeddingIsReady => false;
}

class _FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 可变 state 的假 Notifier（用于 AnimatedSize 态切换断言）。
class _MutableSmartReplyNotifier extends SmartReplyNotifier {
  _MutableSmartReplyNotifier(this._current, super.conversationId);

  SmartReplyState _current;

  @override
  SmartReplyState build() => _current;

  void update(SmartReplyState next) {
    _current = next;
    state = next;
  }
}

/// 记录 retry 调用次数的假 Notifier（UAT 01B-5：验证 OOM 重试按钮触发 retry）。
class _RetryTrackingNotifier extends SmartReplyNotifier {
  _RetryTrackingNotifier(this._forced, super.conversationId);

  final SmartReplyState _forced;
  bool retried = false;

  @override
  SmartReplyState build() => _forced;

  @override
  void retry() {
    retried = true;
  }
}

const _kConversationId = 'c1';

Widget _build(SmartReplyState state,
    {TextEditingController? inputController,
    ModelManager? modelManager}) {
  return ProviderScope(
    overrides: [
      smartReplyProvider.overrideWith2(
        (id) => FakeSmartReplyNotifier(state, id),
      ),
      modelManagerProvider.overrideWithValue(
        modelManager ?? FakeModelManagerNoEmbed(),
      ),
      chatNotifierProvider(_kConversationId)
          .overrideWith(() => FakeChatNotifier(_kConversationId)),
      aiContextPrefProvider.overrideWith(() => FakeAiContextNotifier(false)),
      if (inputController != null)
        chatInputControllerProvider(_kConversationId).overrideWithValue(inputController),
    ],
    child: const MaterialApp(
      home: Scaffold(body: SmartReplyContent(conversationId: _kConversationId)),
    ),
  );
}

/// 用指定 Notifier 构建 [SmartReplyContent]（用于 AnimatedSize 态切换 / OOM 重试断言）。
Widget _buildNotifier(SmartReplyNotifier notifier,
    {TextEditingController? inputController}) {
  return ProviderScope(
    overrides: [
      smartReplyProvider.overrideWith2((id) => notifier),
      modelManagerProvider.overrideWithValue(FakeModelManagerNoEmbed()),
      chatNotifierProvider(_kConversationId)
          .overrideWith(() => FakeChatNotifier(_kConversationId)),
      aiContextPrefProvider.overrideWith(() => FakeAiContextNotifier(false)),
      if (inputController != null)
        chatInputControllerProvider(_kConversationId).overrideWithValue(inputController),
    ],
    child: const MaterialApp(
      home: Scaffold(body: SmartReplyContent(conversationId: _kConversationId)),
    ),
  );
}

/// AIGC 合规标识（已移至面板底部常驻，内容体不再渲染，故 bar 内应找不到）。
const _kAiTag = '「AI」由 AI 生成，仅供参考';

void main() {
  testWidgets('Idle → 完全隐藏（无 [AI] 标签、无候选）', (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyIdle(ReplyMode.contextReply)),
    );
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Unavailable(reason=null) → 完全隐藏', (tester) async {
    await tester.pumpWidget(_build(const SmartReplyUnavailable(null)));
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Unavailable(reason) → 显示原因文案', (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyUnavailable('AI 未启用 / 模型未加载')),
    );
    expect(find.text('AI 未启用 / 模型未加载'), findsOneWidget);
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Unavailable(reason) → 附「去下载」按钮（断层 A 双向引导）',
      (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyUnavailable('聊天模型未下载')),
    );
    expect(find.text('聊天模型未下载'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '去下载'), findsOneWidget);
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Unavailable → 点击「去下载」跳转模型设置页（不弹走会话页）', (tester) async {
    // 回归保护：内嵌面板无 BottomSheet，「去下载」应仅 push 模型设置页；
    // 若残留 maybePop 会误弹走承载 SmartReplyContent 的会话页路由。
    // 真实场景 ChatPage 是被 push 的顶层路由（其下还有会话列表页），故测试
    // 从根路由 push 到 /chat（模拟 ChatPage），再触发「去下载」，以捕获该回归。
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => context.push('/chat'),
                  child: const Text('进入会话'),
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/chat',
          builder: (_, _) => const Scaffold(
            body: SmartReplyContent(conversationId: _kConversationId),
          ),
        ),
        GoRoute(
          path: RoutePaths.modelSetup,
          builder: (_, _) => const Scaffold(body: Text('模型设置页')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          smartReplyProvider.overrideWith2(
            (id) => FakeSmartReplyNotifier(
              const SmartReplyUnavailable('聊天模型未下载'),
              id,
            ),
          ),
          modelManagerProvider.overrideWithValue(FakeModelManagerNoEmbed()),
          chatNotifierProvider(_kConversationId)
              .overrideWith(() => FakeChatNotifier(_kConversationId)),
          aiContextPrefProvider.overrideWith(() => FakeAiContextNotifier(false)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 从根路由 push 进入 /chat（模拟 ChatPage 为可弹走的顶层路由）。
    await tester.tap(find.text('进入会话'));
    await tester.pumpAndSettle();
    expect(find.text('聊天模型未下载'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '去下载'));
    await tester.pumpAndSettle();

    // 已跳转至模型设置页（原不可用态文案不再渲染）。
    expect(find.text('模型设置页'), findsOneWidget);
    expect(find.text('聊天模型未下载'), findsNothing);

    // 回归保护：从模型设置页返回应回到会话页（证明会话路由未被 maybePop 弹走）。
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('聊天模型未下载'), findsOneWidget,
        reason: '会话页（SmartReplyContent 所在路由）不应被 maybePop 弹走');
  });

  testWidgets('Loading → 显示「AI 推理中...」', (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyModelLoading(ModelLoadStage.warming, ReplyMode.contextReply)),
    );
    expect(find.text('AI 推理中...'), findsOneWidget);
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Loading(oomRetry) → 显示 OOM 提示 + 重试按钮（UAT 01B-5）',
      (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyModelLoading(
        ModelLoadStage.oomRetry,
        ReplyMode.inputPolish,
      )),
    );
    expect(find.text('内存不足，请释放内存后重试'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '重试'), findsOneWidget);
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Loading(oomRetry) → 点击重试触发 retry 重新生成', (tester) async {
    final notifier = _RetryTrackingNotifier(
      const SmartReplyModelLoading(
        ModelLoadStage.oomRetry,
        ReplyMode.inputPolish,
      ),
      _kConversationId,
    );
    await tester.pumpWidget(_buildNotifier(notifier));
    // 用固定帧 pump 而非 pumpAndSettle：Loading 态含无限旋转 spinner，
    // pumpAndSettle 会因动画永不结束而超时。
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await tester.pump();
    expect(notifier.retried, isTrue,
        reason: '点击 OOM 重试按钮应触发 notifier.retry');
  });

  testWidgets('Ready → 候选卡片渲染 + 无伪流式光标（诚实终态 b7）', (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [SmartReplyCandidate(text: '好的，没问题', index: 0)],
        ReplyMode.contextReply,
      )),
    );
    expect(find.text('好的，没问题'), findsOneWidget);
    // 伪流式闪烁光标 '|' 已移除（b7 诚实终态）。
    expect(find.text('|'), findsNothing);
    // AIGC 标识已移至面板，内容体内不再渲染。
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Ready → 候选卡片列表（多条）均渲染', (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [
          SmartReplyCandidate(text: '你好呀', index: 0),
          SmartReplyCandidate(text: '在的，怎么了', index: 1),
        ],
        ReplyMode.contextReply,
      )),
    );
    expect(find.text('你好呀'), findsOneWidget);
    expect(find.text('在的，怎么了'), findsOneWidget);
  });

  testWidgets('Error → 错误文案 + 重试按钮', (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyError(
        'AI 生成失败，点击重试',
        ReplyMode.contextReply,
      )),
    );
    expect(find.text('AI 生成失败，点击重试'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '重试'), findsOneWidget);
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Ready(inputPolish) → 渲染润色风格 ChoiceChip', (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [SmartReplyCandidate(text: '您好', index: 0)],
        ReplyMode.inputPolish,
        PolishStyle.formal,
      )),
    );
    expect(find.widgetWithText(ChoiceChip, '更正式'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '更简洁'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '更友好'), findsOneWidget);
  });

  testWidgets('单行紧凑条不再渲染 embedding 语义降级提示（紧凑化设计）',
      (tester) async {
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [SmartReplyCandidate(text: '你好', index: 0)],
        ReplyMode.contextReply,
      )),
    );
    // 内嵌单行紧凑条：为保持单行高度，原半屏面板的 embedding 提示被有意移除
    // （禁用段置灰本身已传达语义，不再占面板空间）。
    expect(find.text('语义增强未启用：内置 Embedding 模型将在首次使用时加载'),
        findsNothing);
  });

  testWidgets('点击候选 → applyCandidate 填入输入框（冻结重算）', (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      _build(
        const SmartReplyReady(
          [SmartReplyCandidate(text: '在的吗', index: 0)],
          ReplyMode.contextReply,
        ),
        inputController: c,
      ),
    );
    await tester.tap(find.text('在的吗'));
    await tester.pump();
    expect(c.text, '在的吗');
  });

  testWidgets('竖屏布局 → 模式切换与候选均正常渲染（无 unbounded 断言）',
      (tester) async {
    // 默认测试视口（800x600）为横屏，此处显式切竖屏回归 _Body 竖屏分支。
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [SmartReplyCandidate(text: '你好呀', index: 0)],
        ReplyMode.contextReply,
      )),
    );
    expect(find.text('你好呀'), findsOneWidget);
    expect(find.text('建议'), findsOneWidget);
    expect(find.text('润色'), findsOneWidget);
  });

  testWidgets('Ready(inputPolish) 窄屏 → 润色风格 chip 不溢出（Wrap 换行）',
      (tester) async {
    // 模拟 mobile 窄屏（360px）。
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [SmartReplyCandidate(text: '您好', index: 0)],
        ReplyMode.inputPolish,
        PolishStyle.formal,
      )),
    );
    // 三个润色风格 chip 都渲染（不因溢出被吞）。
    expect(find.widgetWithText(ChoiceChip, '更正式'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '更简洁'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '更友好'), findsOneWidget);
    // 无溢出错误（若溢出 Flutter 测试会抛 RenderFlex overflowed 异常）。
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ready 窄屏 → 候选区占满内容区全宽（不被模式切换/耗时行挤压）',
      (tester) async {
    // mobile 窄屏。
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [SmartReplyCandidate(text: '这是一条较长的候选建议文本用于验证宽度', index: 0)],
        ReplyMode.contextReply,
      )),
    );
    // 候选文本宽度应接近容器宽（tab 与耗时在独立上方行，不挤占候选行）。
    final candidateText = find.text('这是一条较长的候选建议文本用于验证宽度');
    final textWidth = tester.getSize(candidateText).width;
    final container = find.byType(SmartReplyContent);
    final containerWidth = tester.getSize(container).width;
    // 候选文本至少占容器 70% 宽度（旧版被 tab+耗时挤压时通常 <40%）。
    expect(textWidth, greaterThan(containerWidth * 0.7),
        reason: '候选区应占满内容区全宽，不被顶部模式切换/耗时行挤压');
  });

  testWidgets('Ready → 候选纵向堆叠（方案 A）：多条不在同一行，长文本不单行截断',
      (tester) async {
    const longText = '这是一条比较长的智能回复建议文本，完整内容应当可见而不被截断';
    await tester.pumpWidget(
      _build(const SmartReplyReady(
        [
          SmartReplyCandidate(text: longText, index: 0),
          SmartReplyCandidate(text: '第二条建议', index: 1),
        ],
        ReplyMode.contextReply,
      )),
    );
    // 两条候选都在。
    expect(find.text(longText), findsOneWidget);
    expect(find.text('第二条建议'), findsOneWidget);
    // 纵向堆叠验证：两条候选的 y 坐标不同（不在同一行）。
    final yLong = tester.getTopLeft(find.text(longText)).dy;
    final ySecond = tester.getTopLeft(find.text('第二条建议')).dy;
    expect(ySecond, greaterThan(yLong),
        reason: '候选应纵向堆叠（第二条在第一条下方），而非同一行横向排列');
    // 长文本未被单行省略号截断（Text 组件存在且非省略号）。
    final longTextWidget = tester.widget<Text>(find.text(longText));
    expect(longTextWidget.maxLines, 2,
        reason: '纵向堆叠卡片允许 1~2 行完整显示长建议');
    expect(longTextWidget.overflow, TextOverflow.ellipsis,
        reason: '2 行后仍省略兜底');
  });

  testWidgets('五态切换：Ready 候选 3 条 → Idle 内容区仍可见（模式切换 + 内联提示）',
      (tester) async {
    final notifier = _MutableSmartReplyNotifier(
      const SmartReplyReady(
        [
          SmartReplyCandidate(text: '回复一', index: 0),
          SmartReplyCandidate(text: '回复二', index: 1),
          SmartReplyCandidate(text: '回复三', index: 2),
        ],
        ReplyMode.contextReply,
      ),
      _kConversationId,
    );
    await tester.pumpWidget(_buildNotifier(notifier));
    await tester.pumpAndSettle();

    // AnimatedSize 包裹内容体，候选态高度 > 0。
    expect(find.byType(AnimatedSize), findsWidgets);
    final sizeWithCandidates = tester.getSize(find.byType(AnimatedSize));
    expect(sizeWithCandidates.height, greaterThan(0));

    // 切到 Idle：核心功能（模式切换 + 内联提示）保持可见，panel 不再收缩为 0
    // （旧设计 Idle 时内容体 shrink，导致 panel 高度跳变错位）。
    notifier.update(const SmartReplyIdle(ReplyMode.contextReply));
    await tester.pumpAndSettle();

    final sizeIdle = tester.getSize(find.byType(AnimatedSize));
    expect(sizeIdle.height, greaterThan(0),
        reason: 'Idle 态内容区仍渲染（模式切换 + 内联提示），panel 不可收缩为 0');
    // 核心功能 1：模式切换可见。
    expect(find.text('建议'), findsOneWidget);
    expect(find.text('润色'), findsOneWidget);
    // 候选不渲染（Idle 无候选），改用内联就绪提示。
    expect(find.text('回复一'), findsNothing);
    expect(find.textContaining('输入内容以获取 AI 建议'), findsOneWidget);
  });
}
