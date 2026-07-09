import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/oom_monitor_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/oom_banner.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_bar.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/features/chat/ui/chat_input_bar.dart';
import 'package:nebula_flutter/features/chat/ui/chat_page.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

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

/// 监控状态恒为 Safe（OomBanner → SizedBox.shrink，无横幅），且禁用周期轮询，
/// 避免测试环境产生无主 Timer（pending timer 泄漏）。
class FakeOomMonitor extends OomMonitor {
  FakeOomMonitor() : super(FakeDetector(), startPolling: false);
}

/// 固定返回指定 state 的假 SmartReplyNotifier（验证 ChatPage 集成行为）。
class FakeSmartReplyNotifier extends SmartReplyNotifier {
  FakeSmartReplyNotifier(this._forced, super.conversationId);

  final SmartReplyState _forced;

  @override
  SmartReplyState build() => _forced;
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

const _kConvId = 'c1';

/// 用可控 SmartReplyState 构建 ChatPage（返回 (container, widget) 以便读取终态）。
(ProviderContainer, Widget) _build(
  SmartReplyState smartReplyState, {
  TextEditingController? inputController,
}) {
  final container = ProviderContainer(overrides: [
    chatNotifierProvider(_kConvId).overrideWith(() => FakeChatNotifier(_kConvId)),
    smartReplyProvider.overrideWith2(
      (id) => FakeSmartReplyNotifier(smartReplyState, id),
    ),
    modelManagerProvider.overrideWithValue(FakeModelManagerReady()),
    oomMonitorProvider.overrideWithValue(FakeOomMonitor()),
    if (inputController != null)
      chatInputControllerProvider.overrideWithValue(inputController),
  ]);
  final widget = UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: ChatPage(conversationId: _kConvId),
    ),
  );
  return (container, widget);
}

void main() {
  testWidgets('ChatPage 应可导入', (tester) async {
    expect(const ChatPage(conversationId: 'test'), isA<ChatPage>());
  });

  testWidgets('集成：OomBanner 顶部挂位 + SmartReplyBar + ChatInputBar 均在树',
      (tester) async {
    final (container, widget) = _build(
      SmartReplyUnavailable(null),
    );
    await tester.pumpWidget(widget);
    await tester.pump();
    // OomBanner 顶部挂位（Safe → SizedBox.shrink，但组件本身在树）
    expect(find.byType(OomBanner), findsOneWidget);
    // SmartReplyBar 插位于 ListView 与 ChatInputBar 之间
    expect(find.byType(SmartReplyBar), findsOneWidget);
    expect(find.byType(ChatInputBar), findsOneWidget);
    // 树序：body Column 直接子节点顺序应为 OomBanner < (Expanded>ListView) <
    // SmartReplyBar < ChatInputBar
    final bodyColumn = tester.element(find.byType(Column));
    final childTypes = <Type>[];
    bodyColumn.visitChildElements((e) => childTypes.add(e.widget.runtimeType));
    expect(childTypes.indexOf(OomBanner), lessThan(childTypes.indexOf(SmartReplyBar)),
        reason: 'OomBanner 应在 SmartReplyBar 之前');
    expect(
        childTypes.indexOf(SmartReplyBar),
        lessThan(childTypes.indexOf(ChatInputBar)),
        reason: 'SmartReplyBar 应在 ChatInputBar 之前');
  });

  testWidgets('集成：Scaffold.resizeToAvoidBottomInset 为 true（键盘推挤）',
      (tester) async {
    final (container, widget) = _build(SmartReplyUnavailable(null));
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
  });

  testWidgets('集成：SmartReplyBar Ready 候选 ActionChip 点击填入输入框',
      (tester) async {
    final input = TextEditingController();
    final (container, widget) = _build(
      SmartReplyReady(
        [SmartReplyCandidate(text: '在的吗', index: 0)],
        ReplyMode.contextReply,
      ),
      inputController: input,
    );
    await tester.pumpWidget(widget);
    await tester.pump();
    await tester.tap(find.widgetWithText(ActionChip, '在的吗'));
    await tester.pump();
    expect(input.text, '在的吗');
  });

  testWidgets('集成：发消息 → smartReplyProvider 回到 Idle（取消链）',
      (tester) async {
    final input = TextEditingController();
    final (container, widget) = _build(
      SmartReplyReady(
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
    // onSend 后 ChatPage 调用 smartReplyProvider.cancel() → Idle
    expect(container.read(smartReplyProvider(_kConvId)), isA<SmartReplyIdle>());
  });
}
