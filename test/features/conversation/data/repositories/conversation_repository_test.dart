import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import '../../../../core/services/grpc/fakes/fake_grpc_caller.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository.dart';

class _FakeEngine extends FakeGrpcCaller {
  _FakeEngine();
}

void main() {
  group('ConversationRepository', () {
    late ConversationRepository repo;

    setUp(() {
      repo = ConversationRepository(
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
      expect(repo, isA<ConversationRepository>());
    });

    test('list 方法签名存在', () {
      expect(repo.list, isA<Function>());
    });
  });
}
