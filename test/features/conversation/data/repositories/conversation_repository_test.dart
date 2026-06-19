import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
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
  group('ConversationRepository', () {
    late _RecordingFakeCodec codec;
    late ConversationRepository repo;

    setUp(() {
      codec = _RecordingFakeCodec();
      repo = ConversationRepository(codec: codec);
    });

    test('list 调用 conversation/list 并传递 cursor/limit', () async {
      codec.mockResponse('conversation/list', ConvListResp());

      await repo.list(cursor: 10, limit: 25);

      expect(codec.calls, hasLength(1));
      expect(codec.calls.first.method, equals('conversation/list'));
      final req = codec.calls.first.request as ConvListReq;
      expect(req.cursor.toInt(), equals(10));
      expect(req.limit, equals(25));
    });

    test('list 使用默认 cursor=0/limit=50', () async {
      codec.mockResponse('conversation/list', ConvListResp());

      await repo.list();

      final req = codec.calls.first.request as ConvListReq;
      expect(req.cursor.toInt(), equals(0));
      expect(req.limit, equals(50));
    });

    test('groupMembers 调用 conversation/group_members 并传递 conversationId', () async {
      codec.mockResponse('conversation/group_members', GroupMembersResp());

      await repo.groupMembers('group-conv-1');

      expect(codec.calls, hasLength(1));
      expect(
        codec.calls.first.method,
        equals('conversation/group_members'),
      );
      final req = codec.calls.first.request as GroupMembersReq;
      expect(req.conversationId, equals('group-conv-1'));
    });

    test('list 不会调用 groupMembers 等其他方法', () async {
      codec.mockResponse('conversation/list', ConvListResp());

      await repo.list();

      final methods = codec.calls.map((c) => c.method).toList();
      expect(methods, equals(['conversation/list']));
      expect(methods, isNot(contains('conversation/group_members')));
    });
  });
}
