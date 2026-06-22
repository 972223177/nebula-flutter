import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/local/hive_service.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

// ==========================================================================
// Fakes
// ==========================================================================

class FakeTokenManagerForConv implements TokenManager {
  @override
  int? getCurrentUserId() => 42;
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

class FakeHiveBox<T> {
  final Map<String, T> _data = {};
  Iterable<T> get values => _data.values;
  Future<void> put(dynamic key, dynamic value) async {
    _data[key.toString()] = value as T;
  }
}

class _FakeBoxProxy<T> implements Box<T> {
  final FakeHiveBox<dynamic> _fake;
  _FakeBoxProxy(this._fake);

  @override
  Iterable<T> get values => _fake.values.cast<T>();

  @override
  Future<void> put(dynamic key, dynamic value) => _fake.put(key, value);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeHiveService extends HiveService {
  // 使用 dynamic 类型存储，避免泛型类型转换问题
  final Map<String, FakeHiveBox<dynamic>> _boxes = {};

  @override
  Future<Box<T>> registerBox<T>(String name) async {
    if (!_boxes.containsKey(name)) {
      _boxes[name] = FakeHiveBox<dynamic>();
    }
    return _FakeBoxProxy<T>(_boxes[name]! as FakeHiveBox<dynamic>);
  }

  @override
  Future<void> put(String boxName, String key, dynamic value) async {
    final box = _boxes.putIfAbsent(boxName, () => FakeHiveBox<dynamic>());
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

class FakeConversationRepository extends ConversationRepository {
  FakeConversationRepository() : super(codec: FakeGrpcCodec());

  @override
  Future<ConvListResp> list({int limit = 50, int cursor = 0}) async {
    return ConvListResp(
      conversations: [
        ConversationBrief(
          conversationId: 'conv-1',
          type: 'single',
          name: 'Alice',
          lastMessagePreview: '你好',
          lastMessageTs: Int64(3000),
          lastUpdatedAt: Int64(3000),
        ),
        ConversationBrief(
          conversationId: 'conv-2',
          type: 'single',
          name: 'Bob',
          lastMessagePreview: '在吗？',
          lastMessageTs: Int64(2000),
          lastUpdatedAt: Int64(2000),
        ),
        ConversationBrief(
          conversationId: 'conv-3',
          type: 'single',
          name: 'Charlie',
          lastMessagePreview: '好的',
          lastMessageTs: Int64(1000),
          lastUpdatedAt: Int64(1000),
        ),
      ],
    );
  }
}

class FakePushEventDispatcher extends PushEventDispatcher {
  FakePushEventDispatcher() : super(FakeGrpcCodec());

  final onChatMessageController = StreamController<ChatMessage>.broadcast();
  final onReadReceiptController =
      StreamController<ReadReceiptPayload>.broadcast();
  final onDeliveryAckController =
      StreamController<DeliveryAckPayload>.broadcast();
  final onFriendRequestController =
      StreamController<FriendRequestPayload>.broadcast();
  final onFriendAcceptedController =
      StreamController<FriendAcceptedPayload>.broadcast();

  @override
  Stream<ChatMessage> get onChatMessage => onChatMessageController.stream;

  @override
  Stream<ReadReceiptPayload> get onReadReceipt =>
      onReadReceiptController.stream;

  @override
  Stream<DeliveryAckPayload> get onDeliveryAck =>
      onDeliveryAckController.stream;

  @override
  Stream<FriendRequestPayload> get onFriendRequest =>
      onFriendRequestController.stream;

  @override
  Stream<FriendAcceptedPayload> get onFriendAccepted =>
      onFriendAcceptedController.stream;

  void dispose() {
    onChatMessageController.close();
    onReadReceiptController.close();
    onDeliveryAckController.close();
    onFriendRequestController.close();
    onFriendAcceptedController.close();
  }
}

// ==========================================================================
// Tests
// ==========================================================================

void main() {
  group('ConversationListNotifier', () {
    test('build 初始状态 应返回 ConvListLoading', () async {
      final fakeHive = FakeHiveService();
      final fakeRepo = FakeConversationRepository();
      final fakeDispatcher = FakePushEventDispatcher();
      final fakeTokenManager = FakeTokenManagerForConv();

      final container = ProviderContainer(overrides: [
        conversationRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      final state = container.read(conversationListProvider);
      expect(state, isA<ConvListLoading>());

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('refresh 完成后 应返回 ConvListLoaded', () async {
      final fakeHive = FakeHiveService();
      final fakeRepo = FakeConversationRepository();
      final fakeDispatcher = FakePushEventDispatcher();
      final fakeTokenManager = FakeTokenManagerForConv();

      final container = ProviderContainer(overrides: [
        conversationRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await container.read(conversationListProvider.notifier).refresh();

      final state = container.read(conversationListProvider);
      expect(state, isA<ConvListLoaded>());
      final loaded = state as ConvListLoaded;
      expect(loaded.conversations.length, equals(3));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('排序 按 lastUpdatedAt 降序 应正确排序', () async {
      final fakeHive = FakeHiveService();
      final fakeRepo = FakeConversationRepository();
      final fakeDispatcher = FakePushEventDispatcher();
      final fakeTokenManager = FakeTokenManagerForConv();

      final container = ProviderContainer(overrides: [
        conversationRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      // 等 build 的异步操作完成
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final s = container.read(conversationListProvider);
        if (s is ConvListLoaded) {
          // FakeConversationRepository 返回 3 个会话，lastUpdatedAt 分别为 3000, 2000, 1000
          // 排序规则：未读优先（全部为0）→ lastUpdatedAt 降序
          expect(s.conversations.length, equals(3));
          expect(s.conversations[0].lastUpdatedAt, greaterThanOrEqualTo(s.conversations[1].lastUpdatedAt));
          expect(s.conversations[1].lastUpdatedAt, greaterThanOrEqualTo(s.conversations[2].lastUpdatedAt));
          break;
        }
        if (s is ConvListError) {
          fail('不应出现 ConvListError: ${s.message}');
        }
        if (i == 19) {
          fail('异步操作在 ${(i + 1) * 50}ms 内未能完成');
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('收到 CHAT_MESSAGE push 应更新未读计数和预览', () async {
      final fakeHive = FakeHiveService();
      final fakeRepo = FakeConversationRepository();
      final fakeDispatcher = FakePushEventDispatcher();
      final fakeTokenManager = FakeTokenManagerForConv();

      final container = ProviderContainer(overrides: [
        conversationRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await container.read(conversationListProvider.notifier).refresh();

      final msg = ChatMessage(
        conversationId: 'conv-1',
        content: '新消息内容',
        serverTs: Int64(5000),
        msgId: Int64(100),
      );
      fakeDispatcher.onChatMessageController.add(msg);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = container.read(conversationListProvider);
      expect(state, isA<ConvListLoaded>());
      final loaded = state as ConvListLoaded;

      final conv1 = loaded.conversations.firstWhere(
        (c) => c.conversationId == 'conv-1',
      );
      expect(conv1.lastMessagePreview, equals('新消息内容'));
      expect(conv1.unreadCount, equals(1));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });

    test('收到不存在的会话 push 应创建新会话', () async {
      final fakeHive = FakeHiveService();
      final fakeRepo = FakeConversationRepository();
      final fakeDispatcher = FakePushEventDispatcher();
      final fakeTokenManager = FakeTokenManagerForConv();

      final container = ProviderContainer(overrides: [
        conversationRepositoryProvider.overrideWithValue(fakeRepo),
        authStatusProvider.overrideWithValue(AuthStatus.authenticated),
        pushEventDispatcherProvider.overrideWithValue(fakeDispatcher),
        hiveServiceProvider.overrideWithValue(fakeHive),
        tokenManagerProvider.overrideWithValue(fakeTokenManager),
      ]);

      await container.read(conversationListProvider.notifier).refresh();

      final msg = ChatMessage(
        conversationId: 'conv-new',
        content: '来自新会话',
        serverTs: Int64(6000),
        msgId: Int64(101),
      );
      fakeDispatcher.onChatMessageController.add(msg);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = container.read(conversationListProvider);
      expect(state, isA<ConvListLoaded>());
      final loaded = state as ConvListLoaded;

      final convNew = loaded.conversations.firstWhere(
        (c) => c.conversationId == 'conv-new',
      );
      expect(convNew.lastMessagePreview, equals('来自新会话'));
      expect(convNew.unreadCount, equals(1));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      fakeDispatcher.dispose();
      container.dispose();
    });
  });
}
