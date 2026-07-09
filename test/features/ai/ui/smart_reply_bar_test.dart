import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_bar.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// 强制返回指定 state 的假 Notifier（仅测试六态映射，不触发真实生成）。
class FakeSmartReplyNotifier extends SmartReplyNotifier {
  FakeSmartReplyNotifier(this._forced, super.conversationId);

  final SmartReplyState _forced;

  @override
  SmartReplyState build() => _forced;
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
      if (inputController != null)
        chatInputControllerProvider.overrideWithValue(inputController),
    ],
    child: MaterialApp(
      home: Scaffold(body: SmartReplyBar(conversationId: _kConversationId)),
    ),
  );
}

const _kAiTag = '「AI」由 AI 生成，仅供参考';

void main() {
  testWidgets('Idle → 完全隐藏（无 [AI] 标签、无候选）', (tester) async {
    await tester.pumpWidget(
      _build(SmartReplyIdle(ReplyMode.contextReply)),
    );
    expect(find.text(_kAiTag), findsNothing);
    expect(find.byType(ActionChip), findsNothing);
  });

  testWidgets('Unavailable(reason=null) → 完全隐藏', (tester) async {
    await tester.pumpWidget(_build(SmartReplyUnavailable(null)));
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Unavailable(reason) → 显示原因文案', (tester) async {
    await tester.pumpWidget(
      _build(SmartReplyUnavailable('AI 未启用 / 模型未加载')),
    );
    expect(find.text('AI 未启用 / 模型未加载'), findsOneWidget);
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Loading → 显示「AI 推理中...」', (tester) async {
    await tester.pumpWidget(
      _build(SmartReplyLoading(ReplyMode.contextReply)),
    );
    expect(find.text('AI 推理中...'), findsOneWidget);
    expect(find.text(_kAiTag), findsNothing);
  });

  testWidgets('Streaming → 显示候选文本 + 闪烁光标', (tester) async {
    await tester.pumpWidget(
      _build(SmartReplyStreaming(
        [SmartReplyCandidate(text: '好的，没问题', index: 0)],
        ReplyMode.contextReply,
      )),
    );
    expect(find.text('好的，没问题'), findsOneWidget);
    // 闪烁光标（'|'）存在
    expect(find.text('|'), findsOneWidget);
  });

  testWidgets('Ready → 候选 ActionChip + [AI] 标签均渲染', (tester) async {
    await tester.pumpWidget(
      _build(SmartReplyReady(
        [
          SmartReplyCandidate(text: '你好呀', index: 0),
          SmartReplyCandidate(text: '在的，怎么了', index: 1),
        ],
        ReplyMode.contextReply,
      )),
    );
    expect(find.widgetWithText(ActionChip, '你好呀'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, '在的，怎么了'), findsOneWidget);
    expect(find.text(_kAiTag), findsOneWidget);
  });

  testWidgets('Error → 错误文案 + 重试按钮', (tester) async {
    await tester.pumpWidget(
      _build(SmartReplyError(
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
      _build(SmartReplyReady(
        [SmartReplyCandidate(text: '您好', index: 0)],
        ReplyMode.inputPolish,
        PolishStyle.formal,
      )),
    );
    expect(find.widgetWithText(ChoiceChip, '更正式'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '更简洁'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '更友好'), findsOneWidget);
  });

  testWidgets('embedding 未就绪 → 语义降级提示', (tester) async {
    await tester.pumpWidget(
      _build(SmartReplyReady(
        [SmartReplyCandidate(text: '你好', index: 0)],
        ReplyMode.contextReply,
      )),
    );
    expect(
      find.text('语义增强未启用：未下载 Embedding 模型'),
      findsOneWidget,
    );
  });

  testWidgets('点击候选 → 填入输入框（chatInputControllerProvider）',
      (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      _build(
        SmartReplyReady(
          [SmartReplyCandidate(text: '在的吗', index: 0)],
          ReplyMode.contextReply,
        ),
        inputController: c,
      ),
    );
    await tester.tap(find.widgetWithText(ActionChip, '在的吗'));
    await tester.pump();
    expect(c.text, '在的吗');
  });
}
