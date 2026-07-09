import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository.dart';

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super(getToken: () => null);
}

void main() {
  group('GroupRepository', () {
    late GroupRepository repo;

    setUp(() {
      repo = GroupRepository(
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
      expect(repo, isA<GroupRepository>());
    });

    test('create 方法签名存在', () {
      expect(repo.create, isA<Function>());
    });

    test('invite 方法签名存在', () {
      expect(repo.invite, isA<Function>());
    });

    test('leave 方法签名存在', () {
      expect(repo.leave, isA<Function>());
    });

    test('kick 方法签名存在', () {
      expect(repo.kick, isA<Function>());
    });

    test('update 方法签名存在', () {
      expect(repo.update, isA<Function>());
    });

    test('groupMembers 方法签名存在', () {
      expect(repo.groupMembers, isA<Function>());
    });
  });
}
