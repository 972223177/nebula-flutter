import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/utils/list_content_equality.dart';

class _Item {
  final int id;
  final String label;
  const _Item(this.id, this.label);
}

List<Object?> _itemKeys(_Item i) => [i.id, i.label];

void main() {
  group('listContentEquals', () {
    final a = const [_Item(1, 'x'), _Item(2, 'y')];
    final bSame = const [_Item(1, 'x'), _Item(2, 'y')];
    final bDiffLabel = const [_Item(1, 'x'), _Item(2, 'z')];
    final bShorter = const [_Item(1, 'x')];

    test('相同引用 应返回 true', () {
      expect(listContentEquals(a, a, project: _itemKeys), isTrue);
    });

    test('长度不等 应 O(1) 返回 false', () {
      expect(listContentEquals(a, bShorter, project: _itemKeys), isFalse);
    });

    test('长度相等且内容相同 应返回 true', () {
      expect(listContentEquals(a, bSame, project: _itemKeys), isTrue);
    });

    test('长度相等但内容不同 应返回 false', () {
      expect(listContentEquals(a, bDiffLabel, project: _itemKeys), isFalse);
    });
  });

  group('listContentEqualsAsync', () {
    final a = const [_Item(1, 'x'), _Item(2, 'y')];
    final bSame = const [_Item(1, 'x'), _Item(2, 'y')];
    final bShorter = const [_Item(1, 'x')];
    final bDiffLabel = const [_Item(1, 'x'), _Item(2, 'z')];

    test('相同引用 应返回 true', () async {
      expect(await listContentEqualsAsync(a, a, project: _itemKeys), isTrue);
    });

    test('长度不等 应 O(1) 返回 false', () async {
      expect(
        await listContentEqualsAsync(a, bShorter, project: _itemKeys),
        isFalse,
      );
    });

    test('长度相等且内容相同 应返回 true(后台 isolate)', () async {
      expect(await listContentEqualsAsync(a, bSame, project: _itemKeys), isTrue);
    });

    test('长度相等但内容不同 应返回 false(后台 isolate)', () async {
      expect(
        await listContentEqualsAsync(a, bDiffLabel, project: _itemKeys),
        isFalse,
      );
    });
  });

  group('distinctContent 流去重', () {
    List<Object?> itemKey(_Item i) => [i.id, i.label];

    test('首条必推,内容相同重发丢弃,变化才推,且顺序保持', () async {
      final src = StreamController<List<_Item>>();
      final out = src.stream.distinctContent(itemKey);
      final future = out.toList(); // 订阅(触发底层 onListen → 订阅 src)

      src.add(const [_Item(1, 'x'), _Item(2, 'y')]); // 首条:lastKeys 为 null → 推
      src.add(const [_Item(1, 'x'), _Item(2, 'y')]); // 内容相同 → 丢弃
      src.add(const [_Item(1, 'x'), _Item(2, 'z')]); // 内容变化 → 推
      src.add(const [_Item(1, 'x'), _Item(2, 'z')]); // 内容相同 → 丢弃
      src.add(const [_Item(1, 'x'), _Item(2, 'y')]); // 变回 → 推
      await src.close();
      final received = await future;

      expect(received, hasLength(3));
      expect(received[0].length, 2);
      expect(received[1].last.label, 'z');
      expect(received[2].last.label, 'y');
    });

    test('长度不同 应触发发射(主线程 O(1) 短路,不丢失)', () async {
      final src = StreamController<List<_Item>>();
      final out = src.stream.distinctContent(itemKey);
      final future = out.toList();

      src.add(const [_Item(1, 'x'), _Item(2, 'y')]); // 首条 → 推
      src.add(const [_Item(1, 'x')]); // 长度变短 → 推
      src.add(const [_Item(1, 'x'), _Item(2, 'y')]); // 长度变长 → 推
      await src.close();
      final received = await future;

      expect(received, hasLength(3));
    });

    test('错误应透传且不破坏已发事件', () async {
      final src = StreamController<List<_Item>>();
      final out = src.stream.distinctContent(itemKey);
      final received = <List<_Item>>[];
      Object? capturedError;
      final sub = out.listen(
        received.add,
        onError: (e) => capturedError = e,
      );

      src.add(const [_Item(1, 'x')]);
      await Future<void>.delayed(Duration.zero);
      src.addError(const _TestError());
      await src.close();
      await sub.cancel();

      expect(received, hasLength(1));
      expect(capturedError, isA<_TestError>());
    });

    test('超长列表(超阈值,走 compute 分支) 去重行为与短列表一致', () async {
      // _Item 每行 2 键 → 1200 行 = 2400 键 > kDistinctContentSyncCompareMaxKeys，
      // 强制走 compute 分支，验证阈值两侧行为一致。
      List<_Item> make(int n, String labelSuffix) => List.generate(
            n,
            (i) => _Item(i, 'x$labelSuffix'),
          );

      final src = StreamController<List<_Item>>();
      final out = src.stream.distinctContent(itemKey);
      final future = out.toList();

      src.add(make(1200, 'a')); // 首条 → 推
      src.add(make(1200, 'a')); // 内容相同 → 丢弃
      src.add(make(1200, 'b')); // 内容变化 → 推
      await src.close();
      final received = await future;

      expect(received, hasLength(2));
      expect(received[1].last.label, 'xb');
    });
  });
}

class _TestError implements Error {
  const _TestError();
  @override
  StackTrace? get stackTrace => null;
}
