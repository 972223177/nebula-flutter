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
}
