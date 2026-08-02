// NebulaToolProvider Approval 拦截单测（Phase 10，AC6 / AC9）。
//
// 验证：high risk / requiresUserConsent 服务强制 Approval（ApprovalManager 三层）；
// svc_* 工具面全走 Approval；低风险纯计算服务免审。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:fixnum/fixnum.dart' as fixnum;
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_definition.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

class _FakeRepo extends ExternalQueryRepository {
  _FakeRepo() : super(_NoopCodec());
  List<ServiceDescriptor> descriptors = [];
  @override
  Future<ListServicesResponse> listServices({
    String? category,
    bool onlyAvailable = false,
    List<String>? ids,
    String? searchKeyword,
  }) async => ListServicesResponse(
    services: descriptors,
    cacheTtlSeconds: fixnum.Int64(300),
    versionHash: 'v1',
  );
  @override
  Future<String> callService(String serviceId, String paramsJson) async => '{}';
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServiceDescriptor _descriptor({
  RiskLevel risk = RiskLevel.LOW,
  bool consent = false,
}) => ServiceDescriptor(
  id: 'svc_test',
  name: '测试服务',
  description: '描述',
  category: 'test',
  inputSchemaJson: '{"type":"object"}',
  outputSchemaJson: '{"type":"object"}',
  riskLevel: risk,
  version: '1.0.0',
  requiresUserConsent: consent,
);

void main() {
  group('NebulaToolProvider Approval 拦截（AC6）', () {
    test('high risk 服务触发 Approval（dialogHandler 被调用），Approved 后执行', () async {
      final repo = _FakeRepo()..descriptors = [_descriptor(risk: RiskLevel.HIGH)];
      final registry = NebulaServiceRegistry(repo);
      var dialogCount = 0;
      final approval = ApprovalManager(
        dialogHandler: (call) async {
          dialogCount++;
          return const ApprovalApproved();
        },
      );
      final provider = NebulaToolProvider(
        registry: registry,
        approval: approval,
        repo: repo,
      );

      await provider.executeToolCall(const ToolCall(name: 'svc_test', arguments: {}));

      expect(dialogCount, 1, reason: 'high risk 服务须触发 Approval 弹窗');
    });

    test('requiresUserConsent 服务强制 Approval（即使 low risk）', () async {
      final repo = _FakeRepo()
        ..descriptors = [_descriptor(risk: RiskLevel.LOW, consent: true)];
      final registry = NebulaServiceRegistry(repo);
      var dialogCount = 0;
      final approval = ApprovalManager(
        dialogHandler: (call) async {
          dialogCount++;
          return const ApprovalRejected();
        },
      );
      final provider = NebulaToolProvider(
        registry: registry,
        approval: approval,
        repo: repo,
      );

      final result = await provider.executeToolCall(
        const ToolCall(name: 'svc_test', arguments: {}),
      );

      expect(dialogCount, 1, reason: 'requiresUserConsent 服务须触发 Approval');
      expect(result.output['error'], contains('拒绝'));
    });

    test('low risk 且无 consent 服务免审（不弹窗直接执行）', () async {
      final repo = _FakeRepo()..descriptors = [_descriptor(risk: RiskLevel.LOW)];
      final registry = NebulaServiceRegistry(repo);
      var dialogCount = 0;
      final approval = ApprovalManager(
        dialogHandler: (call) async {
          dialogCount++;
          return const ApprovalApproved();
        },
      );
      final provider = NebulaToolProvider(
        registry: registry,
        approval: approval,
        repo: repo,
      );

      await provider.executeToolCall(const ToolCall(name: 'svc_test', arguments: {}));

      expect(dialogCount, 0, reason: 'low risk 免审服务不弹窗');
    });

    test('NebulaService.requiresApproval 反映 risk/consent（AC6 契约）', () {
      final repo = _FakeRepo();
      final low = NebulaService.fromProto(_descriptor(risk: RiskLevel.LOW), repo);
      final high = NebulaService.fromProto(_descriptor(risk: RiskLevel.HIGH), repo);
      final consent = NebulaService.fromProto(
        _descriptor(risk: RiskLevel.LOW, consent: true),
        repo,
      );

      expect(low.requiresApproval, isFalse);
      expect(high.requiresApproval, isTrue);
      expect(consent.requiresApproval, isTrue);
    });

    test('svc_* 工具 id 全走 svc_ 前缀命名空间（AC9）', () {
      final repo = _FakeRepo();
      final s = NebulaService.fromProto(_descriptor(), repo);
      expect(s.id, startsWith('svc_'));
    });
  });
}
