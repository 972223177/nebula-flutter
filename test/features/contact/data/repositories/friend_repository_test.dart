import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository.dart';

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super(getToken: () => null);
}

void main() {
  group('FriendRepository', () {
    late FriendRepository repo;

    setUp(() {
      repo = FriendRepository(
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
      expect(repo, isA<FriendRepository>());
    });

    test('list 方法签名存在', () {
      expect(repo.list, isA<Function>());
    });

    test('requests 方法签名存在', () {
      expect(repo.requests, isA<Function>());
    });

    test('add 方法签名存在', () {
      expect(repo.add, isA<Function>());
    });

    test('accept 方法签名存在', () {
      expect(repo.accept, isA<Function>());
    });

    test('reject 方法签名存在', () {
      expect(repo.reject, isA<Function>());
    });
  });
}
