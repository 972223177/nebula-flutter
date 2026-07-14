import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/mvvm/view_state.dart';

void main() {
  group('ViewState 密封类', () {
    test('ViewStateIdle 是 idle 态', () {
      const state = ViewStateIdle<String>();
      expect(state, isA<ViewState<String>>());
    });

    test('ViewStateLoading 是 loading 态', () {
      const state = ViewStateLoading<String>();
      expect(state, isA<ViewState<String>>());
    });

    test('ViewStateSuccess 携带 data', () {
      final state = const ViewStateSuccess<String>('hello');
      expect(state.data, equals('hello'));
      expect(state, isA<ViewState<String>>());
    });

    test('ViewStateError 携带消息、error 和 code', () {
      const state = ViewStateError<String>('出错了', error: 'detail', code: 500);
      expect(state.message, equals('出错了'));
      expect(state.error, equals('detail'));
      expect(state.code, equals(500));
    });

    test('ViewStateError 可只传 message', () {
      const state = ViewStateError<String>('出错了');
      expect(state.message, equals('出错了'));
      expect(state.error, isNull);
      expect(state.code, isNull);
    });

    test('ViewStateEmpty 是空态', () {
      const state = ViewStateEmpty<String>();
      expect(state, isA<ViewState<String>>());
    });

    test('所有 5 态可通过 sealed switch 匹配', () {
      List<ViewState<String>> states = const [
        ViewStateIdle(),
        ViewStateLoading(),
        ViewStateSuccess('data'),
        ViewStateError('err'),
        ViewStateEmpty(),
      ];

      for (final s in states) {
        final label = switch (s) {
          ViewStateIdle() => 'idle',
          ViewStateLoading() => 'loading',
          ViewStateSuccess() => 'success',
          ViewStateError() => 'error',
          ViewStateEmpty() => 'empty',
        };
        expect(label, isNotEmpty);
      }
    });
  });
}
