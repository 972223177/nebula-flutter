// test/core/services/grpc/connection_metrics_test.dart
//
// §3 W2 修复单测：ConnectionMetrics 2 新字段（bufferOverflowDropCount /
// bufferOverflowRejectCount）的值对象行为 + copyWith 正确性。

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_metrics.dart';

void main() {
  group('ConnectionMetrics 新字段（§3 W2）', () {
    test('initial 默认 0', () {
      const m = ConnectionMetrics.initial;
      expect(m.bufferOverflowDropCount, 0);
      expect(m.bufferOverflowRejectCount, 0);
    });

    test('copyWith 仅改 dropCount 保持 rejectCount', () {
      const base = ConnectionMetrics();
      final updated = base.copyWith(bufferOverflowDropCount: 7);
      expect(updated.bufferOverflowDropCount, 7);
      expect(updated.bufferOverflowRejectCount, 0);
    });

    test('copyWith 仅改 rejectCount 保持 dropCount', () {
      const base = ConnectionMetrics();
      final updated = base.copyWith(bufferOverflowRejectCount: 3);
      expect(updated.bufferOverflowDropCount, 0);
      expect(updated.bufferOverflowRejectCount, 3);
    });

    test('copyWith 两字段同时改', () {
      const base = ConnectionMetrics();
      final updated = base.copyWith(
        bufferOverflowDropCount: 10,
        bufferOverflowRejectCount: 5,
      );
      expect(updated.bufferOverflowDropCount, 10);
      expect(updated.bufferOverflowRejectCount, 5);
    });

    test('等价比较（包含新字段）', () {
      const a = ConnectionMetrics(bufferOverflowDropCount: 5);
      const b = ConnectionMetrics(bufferOverflowDropCount: 5);
      const c = ConnectionMetrics(bufferOverflowDropCount: 6);
      expect(a, b);
      expect(a, isNot(c));
    });

    test('hashCode 包含新字段', () {
      const a = ConnectionMetrics(bufferOverflowDropCount: 5);
      const b = ConnectionMetrics(bufferOverflowDropCount: 5);
      expect(a.hashCode, b.hashCode);
    });

    test('toString 包含新字段', () {
      const m = ConnectionMetrics(
        bufferOverflowDropCount: 3,
        bufferOverflowRejectCount: 2,
      );
      final s = m.toString();
      expect(s, contains('overflowDrop=3'));
      expect(s, contains('overflowReject=2'));
    });
  });
}
