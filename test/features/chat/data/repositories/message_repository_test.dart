import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:protobuf/protobuf.dart';

/// 记录所有 sendRequest 调用的 Fake GrpcCodec
class _RecordingFakeCodec implements GrpcCodec {
  final List<
      ({
        String method,
        GeneratedMessage request,
        Map<String, String> metadata,
      })> calls = [];

  /// 按 method 路径返回的 Proto 响应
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
  group('MessageRepository', () {
    late _RecordingFakeCodec codec;
    late MessageRepository repo;

    setUp(() {
      codec = _RecordingFakeCodec();
      repo = MessageRepository(codec: codec);
    });

    test('getSeq 调用 message/seq 并传递 conversationId', () async {
      codec.mockResponse('message/seq', MessageSeqResp(seq: Int64(42)));

      final resp = await repo.getSeq('conv-1');

      expect(resp.seq.toInt(), equals(42));
      expect(codec.calls, hasLength(1));
      expect(codec.calls.first.method, equals('message/seq'));
      expect(
        (codec.calls.first.request as MessageSeqReq).conversationId,
        equals('conv-1'),
      );
    });

    test('pull forward 调用 message/pull 并传递 direction/limit/cursor', () async {
      codec.mockResponse(
        'message/pull',
        PullMessagesResp(messages: [], hasMore: false),
      );

      final resp = await repo.pull(
        'conv-1',
        cursor: 100,
        limit: 30,
        direction: 'forward',
      );

      expect(resp.hasMore, isFalse);
      expect(codec.calls, hasLength(1));
      expect(codec.calls.first.method, equals('message/pull'));
      final req = codec.calls.first.request as PullMessagesReq;
      expect(req.conversationId, equals('conv-1'));
      expect(req.direction, equals('forward'));
      expect(req.limit, equals(30));
      expect(req.cursor.toInt(), equals(100));
    });

    test('pull backward 也正确传递 direction=backward', () async {
      codec.mockResponse(
        'message/pull',
        PullMessagesResp(messages: [], hasMore: true),
      );

      await repo.pull('conv-2', direction: 'backward');

      expect(codec.calls, hasLength(1));
      final req = codec.calls.first.request as PullMessagesReq;
      expect(req.direction, equals('backward'));
      expect(req.conversationId, equals('conv-2'));
      expect(req.cursor.toInt(), equals(0));
      expect(req.limit, equals(50));
    });

    test('Repository 不会调用 message/seq 之外的 method', () async {
      codec.mockResponse('message/seq', MessageSeqResp(seq: Int64(1)));

      await repo.getSeq('conv-x');

      final methods = codec.calls.map((c) => c.method).toList();
      expect(methods, equals(['message/seq']));
      expect(methods, isNot(contains('message/pull')));
      expect(methods, isNot(contains('user/login')));
    });
  });
}
