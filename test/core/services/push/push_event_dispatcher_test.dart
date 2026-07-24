import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:protobuf/protobuf.dart';

/// 手动 Fake GrpcCodec：仅控制 [subscribe] 的返回流，[sendRequest] 不在测试范围。
class FakeGrpcCodec implements GrpcCodec {
  /// key = eventType，value = 返回对应 stream 的工厂函数。
  final Map<int, Stream<List<int>> Function(int)> _subscribeFactories = {};

  void mockSubscribe(int eventType, Stream<List<int>> Function(int) factory) {
    _subscribeFactories[eventType] = factory;
  }

  @override
  Stream<T> subscribe<T>({
    required int eventType,
    required T Function(List<int>) fromBuffer,
  }) {
    final factory = _subscribeFactories[eventType];
    if (factory == null) {
      return const Stream.empty();
    }
    return factory(eventType).map((bytes) {
      try {
        return fromBuffer(bytes);
      } catch (e) {
        // 模拟 GrpcCodec.subscribe 的行为：反序列化失败时通过 rethrow 传播到 dispatcher
        rethrow;
      }
    });
  }

  @override
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    throw UnimplementedError('FakeGrpcCodec.sendRequest 不被测试使用');
  }

  @override
  Future<void> send({
    required String method,
    required GeneratedMessage request,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    throw UnimplementedError('FakeGrpcCodec.send 不被测试使用');
  }
}

void main() {
  group('PushEventDispatcher', () {
    late FakeGrpcCodec fakeCodec;
    late PushEventDispatcher dispatcher;

    setUp(() {
      fakeCodec = FakeGrpcCodec();
      dispatcher = PushEventDispatcher(fakeCodec);
    });

    test('订阅 onChatMessage 收到 bytes → 反序列化为 ChatMessage', () async {
      final msg = ChatMessage(
        conversationId: 'conv-1',
        content: 'hello',
        senderUid: Int64(42),
      );
      final bytes = msg.writeToBuffer();
      final controller = StreamController<List<int>>.broadcast();
      fakeCodec.mockSubscribe(1, (_) => controller.stream);

      final received = <ChatMessage>[];
      final sub = dispatcher.onChatMessage.listen(received.add);

      controller.add(bytes);
      await Future<void>.delayed(Duration.zero);
      await controller.close();
      await sub.cancel();

      expect(received.length, equals(1));
      expect(received.first.conversationId, equals('conv-1'));
      expect(received.first.content, equals('hello'));
      expect(received.first.senderUid.toInt(), equals(42));
    });

    test('onLogout 收到 bytes → 触发空事件流（不抛错）', () async {
      final controller = StreamController<List<int>>.broadcast();
      fakeCodec.mockSubscribe(4, (_) => controller.stream);

      var triggered = 0;
      final sub = dispatcher.onLogout.listen((_) => triggered++);

      controller.add(<int>[]); // payload 为空也能触发
      await Future<void>.delayed(Duration.zero);
      await controller.close();
      await sub.cancel();

      expect(triggered, equals(1));
    });

    test('onDisconnect 收到 bytes → 触发空事件流（不抛错）', () async {
      final controller = StreamController<List<int>>.broadcast();
      fakeCodec.mockSubscribe(15, (_) => controller.stream);

      var triggered = 0;
      final sub = dispatcher.onDisconnect.listen((_) => triggered++);

      controller.add(<int>[]);
      await Future<void>.delayed(Duration.zero);
      await controller.close();
      await sub.cancel();

      expect(triggered, equals(1));
    });

    test('反序列化失败 → dispatcher 内部吞掉错误，订阅方收不到事件也不收 error',
        () async {
      // onChatMessage 收到一个无法反序列化的 bytes，fromBuffer 抛错
      final controller = StreamController<List<int>>.broadcast();
      fakeCodec.mockSubscribe(1, (_) => controller.stream);

      var received = 0;
      var errored = 0;
      final sub = dispatcher.onChatMessage.listen(
        (_) => received++,
        onError: (_) => errored++,
      );

      controller.add([0xff, 0xff, 0xff, 0xff]); // 非法 protobuf bytes
      await Future<void>.delayed(Duration.zero);
      await controller.close();
      await sub.cancel();

      // 内部 handleError 吞掉，订阅方收不到事件也收不到 error
      expect(received, equals(0));
      expect(errored, equals(0));
    });

    test('同类型 getter 多次调用返回相同 Stream 实例（lazy 缓存）', () {
      // 第一次访问会创建并缓存，后续返回缓存的同一引用
      final s1 = dispatcher.onChatMessage;
      final s2 = dispatcher.onChatMessage;
      expect(identical(s1, s2), isTrue);

      final f1 = dispatcher.onFriendRequest;
      final f2 = dispatcher.onFriendRequest;
      expect(identical(f1, f2), isTrue);

      // 不同类型不会共用同一 stream
      final logout = dispatcher.onLogout;
      final disconnect = dispatcher.onDisconnect;
      expect(identical(logout, disconnect), isFalse);
    });

    test('payload 为空时 onReadReceipt 仍能正常反序列化（默认空对象）', () async {
      final controller = StreamController<List<int>>.broadcast();
      fakeCodec.mockSubscribe(12, (_) => controller.stream);

      final received = <ReadReceiptPayload>[];
      final sub = dispatcher.onReadReceipt.listen(received.add);

      controller.add(<int>[]);
      await Future<void>.delayed(Duration.zero);
      await controller.close();
      await sub.cancel();

      // 空 bytes 反序列化出空对象（所有字段为默认值），不抛错
      expect(received.length, equals(1));
    });

    test('onFriendRequest 收到 bytes → 反序列化为 FriendRequestPayload',
        () async {
      final payload = FriendRequestPayload(
        fromUid: Int64(99),
        fromUsername: 'alice',
        message: 'hi',
      );
      final bytes = payload.writeToBuffer();
      final controller = StreamController<List<int>>.broadcast();
      fakeCodec.mockSubscribe(2, (_) => controller.stream);

      final received = <FriendRequestPayload>[];
      final sub = dispatcher.onFriendRequest.listen(received.add);

      controller.add(bytes);
      await Future<void>.delayed(Duration.zero);
      await controller.close();
      await sub.cancel();

      expect(received.length, equals(1));
      expect(received.first.fromUsername, equals('alice'));
      expect(received.first.fromUid.toInt(), equals(99));
    });

    test('onGroupCreated 收到 bytes → 反序列化为 GroupCreatedPayload',
        () async {
      final payload = GroupCreatedPayload(
        conversationId: 'group-1',
        name: 'Test Group',
        creatorUid: Int64(7),
      );
      final bytes = payload.writeToBuffer();
      final controller = StreamController<List<int>>.broadcast();
      fakeCodec.mockSubscribe(5, (_) => controller.stream);

      final received = <GroupCreatedPayload>[];
      final sub = dispatcher.onGroupCreated.listen(received.add);

      controller.add(bytes);
      await Future<void>.delayed(Duration.zero);
      await controller.close();
      await sub.cancel();

      expect(received.length, equals(1));
      expect(received.first.conversationId, equals('group-1'));
      expect(received.first.name, equals('Test Group'));
      expect(received.first.creatorUid.toInt(), equals(7));
    });
  });
}
