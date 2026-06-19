import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:protobuf/protobuf.dart';

/// 记录所有 sendRequest 调用的 Fake GrpcCodec
class _RecordingFakeCodec implements GrpcCodec {
  final List<
      ({
        String method,
        GeneratedMessage request,
        Map<String, String> metadata,
      })> calls = [];

  void mockResponse<R extends GeneratedMessage>(String method, R response) {
    _responses[method] = response;
  }

  final Map<String, GeneratedMessage> _responses = {};

  @override
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
  }) async {
    calls.add((method: method, request: request, metadata: metadata));
    final resp = _responses[method];
    if (resp == null) {
      throw StateError('未 mock 方法: $method');
    }
    return resp as R;
  }

  @override
  Stream<T> subscribe<T>({
    required int eventType,
    required T Function(List<int>) fromBuffer,
  }) {
    return const Stream.empty();
  }
}

void main() {
  group('FriendRepository', () {
    late _RecordingFakeCodec codec;
    late FriendRepository repo;

    setUp(() {
      codec = _RecordingFakeCodec();
      repo = FriendRepository(codec: codec);
    });

    test('requests 调用 friend/requests', () async {
      codec.mockResponse('friend/requests', FriendRequestsResp());

      await repo.requests();

      expect(codec.calls, hasLength(1));
      expect(codec.calls.first.method, equals('friend/requests'));
      expect(codec.calls.first.request, isA<FriendRequestsReq>());
    });

    test('list 调用 friend/list 并传递 cursor/limit', () async {
      codec.mockResponse('friend/list', FriendListResp());

      await repo.list(cursor: 20, limit: 30);

      expect(codec.calls, hasLength(1));
      expect(codec.calls.first.method, equals('friend/list'));
      final req = codec.calls.first.request as FriendListReq;
      expect(req.cursor.toInt(), equals(20));
      expect(req.limit, equals(30));
    });

    test('list 使用默认 cursor=0/limit=50', () async {
      codec.mockResponse('friend/list', FriendListResp());

      await repo.list();

      final req = codec.calls.first.request as FriendListReq;
      expect(req.cursor.toInt(), equals(0));
      expect(req.limit, equals(50));
    });

    test('requests 不会调用 friend/list 等其他方法', () async {
      codec.mockResponse('friend/requests', FriendRequestsResp());

      await repo.requests();

      final methods = codec.calls.map((c) => c.method).toList();
      expect(methods, equals(['friend/requests']));
      expect(methods, isNot(contains('friend/list')));
    });
  });
}
