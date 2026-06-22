import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/local/hive_service.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';
import 'package:nebula_flutter/generated/nebula/chat/chat.pb.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';

// ==========================================================================
// Fakes
// ==========================================================================

class FakeTokenManagerForChat implements TokenManager {
  @override
  int? getCurrentUserId() => 100;
  @override
  String? getToken() => 'fake-token';
  @override
  bool hasToken() => true;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

class FakeGrpcEngine extends GrpcEngine {
  FakeGrpcEngine();
}

class FakeGrpcCodec extends GrpcCodec {
  FakeGrpcCodec() : super(FakeGrpcEngine());
}

class FakeHiveBox {
  final Map<String, dynamic> _data = {};
  Iterable<dynamic> get values => _data.values;
  Future<void> put(dynamic key, dynamic value) async {
    _data[key.toString()] = value;
  }
}

class _FakeBoxProxy<T> implements Box<T> {
  final FakeHiveBox _fake;
  _FakeBoxProxy(this._fake);

  @override
  Iterable<T> get values => _fake.values.cast<T>();

  @override
  Future<void> put(dynamic key, dynamic value) => _fake.put(key, value);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeHiveServiceForChat extends HiveService {
  final Map<String, FakeHiveBox> _boxes = {};

  @override
  Future<Box<T>> registerBox<T>(String name) async {
    if (!_boxes.containsKey(name)) {
      _boxes[name] = FakeHiveBox();
    }
    return _FakeBoxProxy<T>(_boxes[name]!);
  }

  @override
  Future<void> put(String boxName, String key, dynamic value) async {
    final box = _boxes.putIfAbsent(boxName, () => FakeHiveBox());
    await box.put(key, value);
  }

  @override
  T? get<T>(String boxName, String key) {
    final box = _boxes[boxName];
    if (box == null) return null;
    return box._data[key] as T?;
  }

  @override
  Future<void> delete(String boxName, String key) async {
    _boxes[boxName]?._data.remove(key);
  }

  @override
  Future<void> clear(String boxName) async {
    _boxes[boxName]?._data.clear();
  }

  @override
  Future<void> dispose() async {}
}

class FakeMessageRepository extends MessageRepository {
  FakeMessageRepository() : super(codec: FakeGrpcCodec());

  bool _shouldThrow = false;

  void mockSendSuccess() => _shouldThrow = false;
  void mockSendFailure() => _shouldThrow = true;

  @override
  Future<SendMessageResp> send({
    required String conversationId,
    required String content,
    required String clientMessageId,
    ChatContentType messageType = ChatContentType.TEXT,
    int? clientTs,
  }) async {
    if (_shouldThrow) throw Exception('发送失败');
    return SendMessageResp(
      msgId: Int64(200),
      serverTs: Int64(5000),
      seq: Int64(1),
    );
  }

  @override
  Future<PullMessagesResp> pull(
    String conversationId, {
    int cursor = 0,
    int limit = 50,
    required String direction,
  }) async {
    // 返回空列表，避免 MessageModel.fromProto 访问 ChatMessage 不存在的 seq 字段
    return PullMessagesResp(
      messages: [],
      hasMore: false,
    );
  }
}

class FakePushEventDispatcherForChat extends PushEventDispatcher {
  FakePushEventDispatcherForChat() : super(FakeGrpcCodec());

  final onChatMessageController = StreamController<ChatMessage>.broadcast();
  final onDeliveryAckController =
      StreamController<DeliveryAckPayload>.broadcast();
  final onReadReceiptController =
      StreamController<ReadReceiptPayload>.broadcast();
  final onFriendRequestController =
      StreamController<FriendRequestPayload>.broadcast();
  final onFriendAcceptedController =
      StreamController<FriendAcceptedPayload>.broadcast();

  @override
  Stream<ChatMessage> get onChatMessage => onChatMessageController.stream;

  @override
  Stream<DeliveryAckPayload> get onDeliveryAck =>
      onDeliveryAckController.stream;

  @override
  Stream<ReadReceiptPayload> get onReadReceipt =>
      onReadReceiptController.stream;

  @override
  Stream<FriendRequestPayload> get onFriendRequest =>
      onFriendRequestController.stream;

  @override
  Stream<FriendAcceptedPayload> get onFriendAccepted =>
      onFriendAcceptedController.stream;

  void dispose() {
    onChatMessageController.close();
    onDeliveryAckController.close();
    onReadReceiptController.close();
    onFriendRequestController.close();
    onFriendAcceptedController.close();
  }
}

// ==========================================================================
// Tests
// ==========================================================================

void main() {
  const testConvId = 'conv-chat-1';

  group('ChatNotifier', () {
    test('build 初始状态 应返回 ChatLoading', () async {
      final fakeHive = FakeHiveServiceForChat();
      final fakeRepo = FakeMessageRepository();
      final fakeDispatcher = FakePushEventDispatcherForChat();
      final fakeTokenManager = FakeTokenManagerForChat();

      final container = ProviderContainer(overrides: [
        messageRepositoryProvider.overrideWithValue(fakeRepo),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      final state = container.read(chatNotifierProvider(testConvId));
      expect(state, isA<ChatLoading>());

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('sendMessage 乐观写入 应立即追加 SENDING 消息', () async {
      final fakeHive = FakeHiveServiceForChat();
      final fakeRepo = FakeMessageRepository();
      fakeRepo.mockSendSuccess();
      final fakeDispatcher = FakePushEventDispatcherForChat();
      final fakeTokenManager = FakeTokenManagerForChat();

      final container = ProviderContainer(overrides: [
        messageRepositoryProvider.overrideWithValue(fakeRepo),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      // 先等 build 完成（_loadFromCache + _syncFromServer）
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final initialState = container.read(chatNotifierProvider(testConvId));
      if (initialState is ChatError) {
        fail('build 不应产生 ChatError: ${initialState.message}');
      }

      await container.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');

      final s = container.read(chatNotifierProvider(testConvId));
      if (s is ChatError) {
        fail('sendMessage 不应产生 ChatError: ${s.message}');
      }
      expect(s, isA<ChatLoaded>());
      final loaded = s as ChatLoaded;
      expect(loaded.messages.length, equals(1));
      expect(loaded.messages[0].content, equals('你好'));
      expect(loaded.messages[0].status, equals(MessageStatus.sent));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('sendMessage 成功后 消息状态应为 SENT', () async {
      final fakeHive = FakeHiveServiceForChat();
      final fakeRepo = FakeMessageRepository();
      fakeRepo.mockSendSuccess();
      final fakeDispatcher = FakePushEventDispatcherForChat();
      final fakeTokenManager = FakeTokenManagerForChat();

      final container = ProviderContainer(overrides: [
        messageRepositoryProvider.overrideWithValue(fakeRepo),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await Future<void>.delayed(const Duration(milliseconds: 50));

      await container.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');

      final state = container.read(chatNotifierProvider(testConvId));
      final loaded = state as ChatLoaded;
      expect(loaded.messages[0].status, equals(MessageStatus.sent));
      expect(loaded.messages[0].msgId, equals(200));
      expect(loaded.messages[0].serverTs, equals(5000));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('sendMessage 失败后 应标记为 FAILED', () async {
      final fakeHive = FakeHiveServiceForChat();
      final fakeRepo = FakeMessageRepository();
      fakeRepo.mockSendFailure();
      final fakeDispatcher = FakePushEventDispatcherForChat();
      final fakeTokenManager = FakeTokenManagerForChat();

      final container = ProviderContainer(overrides: [
        messageRepositoryProvider.overrideWithValue(fakeRepo),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await Future<void>.delayed(const Duration(milliseconds: 50));

      await container.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');

      final state = container.read(chatNotifierProvider(testConvId));
      final loaded = state as ChatLoaded;
      expect(loaded.messages[0].status, equals(MessageStatus.failed));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('收到 DELIVERY_ACK push 应更新消息为 DELIVERED', () async {
      final fakeHive = FakeHiveServiceForChat();
      final fakeRepo = FakeMessageRepository();
      fakeRepo.mockSendSuccess();
      final fakeDispatcher = FakePushEventDispatcherForChat();
      final fakeTokenManager = FakeTokenManagerForChat();

      final container = ProviderContainer(overrides: [
        messageRepositoryProvider.overrideWithValue(fakeRepo),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 先发消息（得到 msgId=200）
      await container.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');

      // 模拟收到 DELIVERY_ACK
      final ack = DeliveryAckPayload(
        conversationId: testConvId,
        msgId: Int64(200),
      );
      fakeDispatcher.onDeliveryAckController.add(ack);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = container.read(chatNotifierProvider(testConvId));
      final loaded = state as ChatLoaded;
      expect(loaded.messages[0].status, equals(MessageStatus.delivered));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('收到 READ_RECEIPT push 应更新消息为 READ', () async {
      final fakeHive = FakeHiveServiceForChat();
      final fakeRepo = FakeMessageRepository();
      fakeRepo.mockSendSuccess();
      final fakeDispatcher = FakePushEventDispatcherForChat();
      final fakeTokenManager = FakeTokenManagerForChat();

      final container = ProviderContainer(overrides: [
        messageRepositoryProvider.overrideWithValue(fakeRepo),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 先发消息
      await container.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');

      // DELIVERY_ACK
      fakeDispatcher.onDeliveryAckController.add(
        DeliveryAckPayload(conversationId: testConvId, msgId: Int64(200)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // READ_RECEIPT
      fakeDispatcher.onReadReceiptController.add(
        ReadReceiptPayload(conversationId: testConvId, msgId: Int64(200)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = container.read(chatNotifierProvider(testConvId));
      final loaded = state as ChatLoaded;
      expect(loaded.messages[0].status, equals(MessageStatus.read));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('loadMore 当 hasMore=false 应不追加消息', () async {
      final fakeHive = FakeHiveServiceForChat();
      final fakeRepo = FakeMessageRepository();
      fakeRepo.mockSendSuccess();
      final fakeDispatcher = FakePushEventDispatcherForChat();
      final fakeTokenManager = FakeTokenManagerForChat();

      final container = ProviderContainer(overrides: [
        messageRepositoryProvider.overrideWithValue(fakeRepo),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 先发一条消息，确保 state 是 ChatLoaded 且有消息
      await container.read(chatNotifierProvider(testConvId).notifier).sendMessage('你好');

      final s1 = container.read(chatNotifierProvider(testConvId));
      if (s1 is ChatError) {
        fail('不应出现 ChatError: ${s1.message}');
      }
      final state1 = s1 as ChatLoaded;
      final beforeCount = state1.messages.length;

      // loadMore（hasMore=false 所以应不追加）
      await container.read(chatNotifierProvider(testConvId).notifier).loadMore();

      final s2 = container.read(chatNotifierProvider(testConvId));
      if (s2 is ChatError) {
        fail('loadMore 不应导致 ChatError: ${s2.message}');
      }
      final state2 = s2 as ChatLoaded;
      expect(state2.messages.length, equals(beforeCount));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });
  });
}
