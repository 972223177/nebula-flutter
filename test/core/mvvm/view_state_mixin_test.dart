import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/mvvm/view_state.dart';
import 'package:nebula_flutter/core/mvvm/view_state_mixin.dart';

Widget buildTestApp(ViewState<String> state, {
  Widget Function(String data)? onSuccess,
  Widget Function()? onLoading,
  Widget Function(String message)? onError,
  Widget Function()? onEmpty,
  Widget Function()? onIdle,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => context.buildByState(state,
          onSuccess: onSuccess ?? (data) => Text('data: $data'),
          onLoading: onLoading ?? (() => const Text('loading...')),
          onError: onError ?? ((msg) => Text('error: $msg')),
          onEmpty: onEmpty ?? (() => const Text('empty')),
          onIdle: onIdle ?? (() => const Text('idle')),
        ),
      ),
    ),
  );
}

void main() {
  group('ViewStateBuildX.buildByState', () {
    testWidgets('ViewStateIdle 渲染空闲状态', (tester) async {
      await tester.pumpWidget(buildTestApp(const ViewStateIdle<String>()));
      expect(find.text('idle'), findsOneWidget);
    });

    testWidgets('ViewStateIdle 无 onIdle 回调时渲染 SizedBox.shrink', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => context.buildByState<String>(
              const ViewStateIdle(),
              onSuccess: (data) => Text('data: $data'),
            ),
          ),
        ),
      ));
      // SizedBox.shrink 不可见，默认文本不存在
      expect(find.text('idle'), findsNothing);
    });

    testWidgets('ViewStateLoading 渲染加载状态', (tester) async {
      await tester.pumpWidget(buildTestApp(const ViewStateLoading<String>()));
      expect(find.text('loading...'), findsOneWidget);
    });

    testWidgets('ViewStateLoading 无 onLoading 时渲染 CircularProgressIndicator', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => context.buildByState<String>(
              const ViewStateLoading(),
              onSuccess: (data) => Text('data: $data'),
            ),
          ),
        ),
      ));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('ViewStateSuccess 渲染成功数据', (tester) async {
      await tester.pumpWidget(buildTestApp(
        const ViewStateSuccess<String>('hello world'),
        onSuccess: (data) => Text('data: $data'),
      ));
      expect(find.text('data: hello world'), findsOneWidget);
    });

    testWidgets('ViewStateError 渲染错误消息', (tester) async {
      await tester.pumpWidget(buildTestApp(
        const ViewStateError<String>('网络错误'),
        onError: (msg) => Text('error: $msg'),
      ));
      expect(find.text('error: 网络错误'), findsOneWidget);
    });

    testWidgets('ViewStateError 无 onError 时渲染默认错误 UI', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => context.buildByState<String>(
              const ViewStateError('出错了'),
              onSuccess: (data) => Text('data: $data'),
            ),
          ),
        ),
      ));
      // 默认错误 UI 包含 error_outline icon
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });

    testWidgets('ViewStateEmpty 渲染空状态', (tester) async {
      await tester.pumpWidget(buildTestApp(
        const ViewStateEmpty<String>(),
        onEmpty: () => const Text('empty'),
      ));
      expect(find.text('empty'), findsOneWidget);
    });

    testWidgets('ViewStateEmpty 无 onEmpty 时渲染默认空状态文字', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => context.buildByState<String>(
              const ViewStateEmpty(),
              onSuccess: (data) => Text('data: $data'),
            ),
          ),
        ),
      ));
      expect(find.text('暂无数据'), findsOneWidget);
    });
  });
}
