import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository.dart';

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super();
}

void main() {
  group('GroupRepository', () {
    late GroupRepository repo;

    setUp(() {
      repo = GroupRepository(codec: GrpcCodec(_FakeEngine()));
    });

    test('应正确构造', () {
      expect(repo, isA<GroupRepository>());
    });

    // 注：真实 gRPC 调用需要后端运行。以下测试验证 Repository 可实例化且
    // 方法签名正确，完整 E2E 测试在集成测试阶段进行。
    test('所有方法签名存在', () {
      expect(repo.create, isA<Function>());
      expect(repo.invite, isA<Function>());
      expect(repo.leave, isA<Function>());
      expect(repo.kick, isA<Function>());
      expect(repo.update, isA<Function>());
      expect(repo.groupMembers, isA<Function>());
    });
  });
}
