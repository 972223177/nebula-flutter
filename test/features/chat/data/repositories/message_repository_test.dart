import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super();
}

void main() {
  group('MessageRepository', () {
    late MessageRepository repo;

    setUp(() {
      repo = MessageRepository(codec: GrpcCodec(_FakeEngine()));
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
  });
}
