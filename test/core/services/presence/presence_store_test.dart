import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/presence/presence_store.dart';

/// 验证 `PresenceStore` 行为(Phase 7 S 任务)。
void main() {
  group('PresenceStore', () {
    late PresenceStore store;

    setUp(() {
      store = PresenceStore();
    });

    test('初始状态:从未 update 的 uid 返回 null', () {
      expect(store.get(1), isNull);
    });

    test('update 后 get 返回最新状态', () {
      store.update(1, PresenceStatus.online);
      final state = store.get(1)!;
      expect(state.uid, equals(1));
      expect(state.status, equals(PresenceStatus.online));
      expect(state.isOnline, isTrue);
      expect(state.lastUpdateMs, greaterThan(0));
    });

    test('update 同一 uid → 覆盖', () {
      store.update(1, PresenceStatus.offline);
      store.update(1, PresenceStatus.online);
      expect(store.get(1)!.isOnline, isTrue);
    });

    test('watch 立即推当前状态(若有)', () async {
      store.update(1, PresenceStatus.online);
      final first = await store.watch(1).first;
      expect(first.isOnline, isTrue);
    });

    test('watch 收到 update 后推送新一帧', () async {
      // 预置:watch 在 _states[1] 已有值时会立即推一帧(online)
      store.update(1, PresenceStatus.online);
      // 让 scheduleMicrotask 推第一帧先发生
      await Future<void>.delayed(Duration.zero);
      // 订阅:此时 _states[1] = online,watch 仍会再推一帧(online)作为初始
      final received = <PresenceState>[];
      final completer = Completer<void>();
      final sub = store.watch(1).listen((s) {
        received.add(s);
        if (received.length >= 2) completer.complete();
      });
      // 触发第二帧
      store.update(1, PresenceStatus.offline);
      await completer.future.timeout(const Duration(seconds: 2));
      await sub.cancel();
      expect(received, hasLength(2));
      expect(received[0].isOnline, isTrue);
      expect(received[1].isOnline, isFalse);
    });

    test('clear 后所有状态丢失', () {
      store.update(1, PresenceStatus.online);
      store.update(2, PresenceStatus.hidden);
      store.clear();
      expect(store.get(1), isNull);
      expect(store.get(2), isNull);
    });

    test('isHidden 判定正确', () {
      store.update(1, PresenceStatus.hidden);
      expect(store.get(1)!.isHidden, isTrue);
    });
  });

  group('PresenceStatus label', () {
    test('0/1/2/其他 → 友好字符串', () {
      expect(PresenceStatus.label(0), equals('在线'));
      expect(PresenceStatus.label(1), equals('离线'));
      expect(PresenceStatus.label(2), equals('隐身'));
      expect(PresenceStatus.label(99), equals('未知'));
    });
  });
}
