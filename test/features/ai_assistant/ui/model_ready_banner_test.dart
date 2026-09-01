/// ModelReadyBanner（模型就绪状态条）widget 测试。
///
/// 覆盖三态渲染：Loading（spinner + 文案）/ Error（文案 + 重试 + 引导按钮）/
/// Ok（不渲染）。注意 Loading 态含无限旋转 spinner，断言一律固定帧 `pump()`，
/// 禁止 `pumpAndSettle`。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart'
    show AiErrorGuide;
import 'package:nebula_flutter/features/ai_assistant/providers/model_readiness.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/model_ready_banner.dart';

/// Fake notifier：build 直接返回给定状态（免触发真实装载）。
class _FakeModelReadyNotifier extends ModelReadyNotifier {
  final ModelReadyState initial;
  _FakeModelReadyNotifier(this.initial);

  @override
  ModelReadyState build() => initial;
}

Widget _wrap(ModelReadyState state) {
  return ProviderScope(
    overrides: [
      modelReadyProvider.overrideWith(() => _FakeModelReadyNotifier(state)),
    ],
    child: const MaterialApp(
      home: Scaffold(body: ModelReadyBanner()),
    ),
  );
}

void main() {
  testWidgets('Loading 态应显示 spinner 与装载中文案', (tester) async {
    await tester.pumpWidget(_wrap(const ModelReadyLoading()));
    await tester.pump(); // 固定帧（spinner 无限动画，禁 pumpAndSettle）
    expect(find.text('模型装载中…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('Ok 态应不渲染任何内容', (tester) async {
    await tester.pumpWidget(_wrap(const ModelReadyOk()));
    await tester.pump();
    expect(find.text('模型装载中…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('Error 态应显示错误文案与重试按钮', (tester) async {
    await tester.pumpWidget(_wrap(const ModelReadyError(
      '模型加载失败，请重试。',
      AiErrorGuide.none,
    )));
    await tester.pump();
    expect(find.text('模型加载失败，请重试。'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    // 非 goToModelSetup 引导不显示「去设置」。
    expect(find.text('去设置'), findsNothing);
  });

  testWidgets('Error(goToModelSetup) 态应额外显示「去设置」引导按钮', (tester) async {
    await tester.pumpWidget(_wrap(const ModelReadyError(
      '默认模型尚未下载。请到「设置 → 模型设置」下载后再试。',
      AiErrorGuide.goToModelSetup,
    )));
    await tester.pump();
    expect(find.text('去设置'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });
}
