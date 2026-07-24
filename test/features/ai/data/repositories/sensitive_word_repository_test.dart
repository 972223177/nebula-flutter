import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/features/ai/data/repositories/sensitive_word_repository.dart';
import 'package:protobuf/protobuf.dart';

import 'package:nebula_flutter/generated/nebula/sensitiveword/sensitive_word.pb.dart';

/// 手动 Fake GrpcCodec：预置一组 [SensitiveWordDownloadResp] 响应队列，
/// [sendRequest] 依次出队返回，用于验证分页聚合与防御逻辑。
class _FakeGrpcCodec implements GrpcCodec {
  final List<SensitiveWordDownloadResp> _queued;
  int sendRequestCount = 0;
  bool reloadCalled = false;

  _FakeGrpcCodec(this._queued);

  @override
  Future<R> sendRequest<T extends GeneratedMessage, R extends GeneratedMessage>({
    required String method,
    required T request,
    required R Function(List<int>) fromBuffer,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    sendRequestCount++;
    if (method == ApiMethods.sensitiveWordReload) {
      // reload 接口无业务响应体，返回空的 SensitiveWordReloadResp 占位。
      reloadCalled = true;
      return SensitiveWordReloadResp() as R;
    }
    return _queued.removeAt(0) as R;
  }

  @override
  Future<void> send({
    required String method,
    required GeneratedMessage request,
    Map<String, String> metadata = const {},
    bool requiresAuth = true,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
    bool idempotent = false,
  }) async {
    reloadCalled = true;
  }

  @override
  Stream<T> subscribe<T>({
    required int eventType,
    required T Function(List<int>) fromBuffer,
  }) =>
      throw UnimplementedError('subscribe 不在本测试范围');
}

void main() {
  group('SensitiveWordRepository', () {
    test('downloadAll 单页（hasMore=false）应 一次性聚合全部词', () async {
      final codec = _FakeGrpcCodec([
        SensitiveWordDownloadResp(words: ['暴力', '色情', '广告'], hasMore: false),
      ]);
      final repo = SensitiveWordRepository(codec: codec);

      final words = await repo.downloadAll();

      expect(words, ['暴力', '色情', '广告']);
      expect(codec.sendRequestCount, 1);
    });

    test('downloadAll 多页（hasMore 翻页）应 跨页聚合且请求次数=页数', () async {
      final codec = _FakeGrpcCodec([
        SensitiveWordDownloadResp(words: ['暴力', '色情'], hasMore: true),
        SensitiveWordDownloadResp(words: ['广告', '赌博'], hasMore: true),
        SensitiveWordDownloadResp(words: ['毒品'], hasMore: false),
      ]);
      final repo = SensitiveWordRepository(codec: codec);

      final words = await repo.downloadAll(pageSize: 2);

      expect(
        words,
        ['暴力', '色情', '广告', '赌博', '毒品'],
      );
      expect(codec.sendRequestCount, 3);
    });

    test('downloadAll 遇空页且 hasMore=true 应 立即终止（不死循环）', () async {
      final codec = _FakeGrpcCodec([
        SensitiveWordDownloadResp(words: ['暴力'], hasMore: true),
        SensitiveWordDownloadResp(words: const [], hasMore: true),
      ]);
      final repo = SensitiveWordRepository(codec: codec);

      final words = await repo.downloadAll();

      expect(words, ['暴力']);
      expect(codec.sendRequestCount, 2);
    });

    test('reload 应 调用 admin/sensitive_word_reload 并显式传播（sendRequest）', () async {
      final codec = _FakeGrpcCodec(const []);
      final repo = SensitiveWordRepository(codec: codec);

      await repo.reload();

      expect(codec.reloadCalled, isTrue);
      expect(codec.sendRequestCount, 1);
    });
  });
}
