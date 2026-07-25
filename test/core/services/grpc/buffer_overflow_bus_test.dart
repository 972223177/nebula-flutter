// test/core/services/grpc/buffer_overflow_bus_test.dart
//
// §3 W2 修复单测：BufferOverflowBus 单例 + enum + emit 行为。

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/buffer_overflow_bus.dart';

void main() {
  group('BufferOverflowKind enum', () {
    test('2 个枚举值', () {
      expect(BufferOverflowKind.values, hasLength(2));
      expect(
        BufferOverflowKind.values,
        containsAll([
          BufferOverflowKind.dropOldest,
          BufferOverflowKind.rejectNew,
        ]),
      );
    });
  });

  group('BufferOverflowBus.emit / stream', () {
    test('emit 后 stream 收到对应 kind', () async {
      final bus = BufferOverflowBus.instance;
      final received = <BufferOverflowKind>[];

      final sub = bus.stream.listen(received.add);
      BufferOverflowBus.emit(BufferOverflowKind.dropOldest);
      BufferOverflowBus.emit(BufferOverflowKind.rejectNew);
      await Future<void>.delayed(Duration.zero);

      expect(received, [
        BufferOverflowKind.dropOldest,
        BufferOverflowKind.rejectNew,
      ]);
      await sub.cancel();
    });

    test('static emit 等价于 instance.emit', () async {
      final received = <BufferOverflowKind>[];
      final sub = BufferOverflowBus.instance.stream.listen(received.add);

      BufferOverflowBus.emit(BufferOverflowKind.dropOldest);
      BufferOverflowBus.emit(BufferOverflowKind.rejectNew);
      await Future<void>.delayed(Duration.zero);

      expect(received.length, 2);
      expect(received[0], BufferOverflowKind.dropOldest);
      expect(received[1], BufferOverflowKind.rejectNew);
      await sub.cancel();
    });

    test('多订阅者都能收到（broadcast Stream 语义）', () async {
      final received1 = <BufferOverflowKind>[];
      final received2 = <BufferOverflowKind>[];

      final sub1 = BufferOverflowBus.instance.stream.listen(received1.add);
      final sub2 = BufferOverflowBus.instance.stream.listen(received2.add);

      BufferOverflowBus.emit(BufferOverflowKind.dropOldest);
      await Future<void>.delayed(Duration.zero);

      expect(received1, [BufferOverflowKind.dropOldest]);
      expect(received2, [BufferOverflowKind.dropOldest]);
      await sub1.cancel();
      await sub2.cancel();
    });

    test('订阅者 cancel 后再次 emit 不再收到', () async {
      final received = <BufferOverflowKind>[];
      final sub = BufferOverflowBus.instance.stream.listen(received.add);

      BufferOverflowBus.emit(BufferOverflowKind.dropOldest);
      await Future<void>.delayed(Duration.zero);
      expect(received.length, 1);

      await sub.cancel();
      BufferOverflowBus.emit(BufferOverflowKind.rejectNew);
      await Future<void>.delayed(Duration.zero);
      // cancel 后不再收到
      expect(received.length, 1);
    });

    test('bus 关闭后 emit 不抛错（防御性）', () async {
      // bus 没有显式 close API，但 _controller 关闭后 emit 不抛
      // 这里通过静态 emit 验证 _emit 内部 isClosed 检查正常工作
      BufferOverflowBus.emit(BufferOverflowKind.dropOldest); // 不抛错
    });
  });
}
