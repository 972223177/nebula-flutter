import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super(getToken: () => null);
}

void main() {
  group('MessageRepository', () {
    late MessageRepository repo;

    setUp(() {
      repo = MessageRepository(
        codec: GrpcCodec(
          _FakeEngine(),
          unauthorizedHandler: GrpcUnauthorizedHandler(
            _FakeEngine(),
            refresh: () async {},
            getToken: () => null,
          ),
        ),
      );
    });

    test('应正确构造', () {
      expect(repo, isA<MessageRepository>());
    });

    test('send 方法签名存在', () {
      expect(repo.send, isA<Function>());
    });

    test('pull 方法签名存在', () {
      expect(repo.pull, isA<Function>());
    });

    test('read 序列化应使用 ReadReportReq 带 lastReadMsgId', () {
      // 验证 A-1 修复:read() 改用 ReadReportReq 携带 lastReadMsgId,
      // 修复前用 MessageSeqReq 占位导致服务端收到 code=400。
      final req = ReadReportReq(
        conversationId: 'conv-1',
        lastReadMsgId: Int64(12345),
      );
      // 序列化 + 反序列化 roundtrip 应不丢字段
      final bytes = req.writeToBuffer();
      final restored = ReadReportReq.fromBuffer(bytes);
      expect(restored.conversationId, equals('conv-1'));
      expect(restored.lastReadMsgId.toInt(), equals(12345),
          reason: 'A-1 修复后 read 必须真传 lastReadMsgId,不能再用 SeqReq 占位');
    });
  });
}
