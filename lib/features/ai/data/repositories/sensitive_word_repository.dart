import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/sensitiveword/sensitive_word.pb.dart';

/// 敏感词词库仓库（服务端动态拉取）。
///
/// 封装 `system/sensitive-word/download` 分页聚合与 `admin/sensitive-word/reload`。
/// 不涉及任何本地 AC 自动机构建（那是 [OutputFilter] 的职责）。
///
/// 错误传播铁律：Repository 不写 try-catch，[GrpcCodec] 已保证 code≠200 时
/// `throw AppException`，直接向上透传；词库拉取失败的语义由调用方（Notifier）决定。
class SensitiveWordRepository {
  SensitiveWordRepository({required this._codec});

  final GrpcCodec _codec;

  /// 分页拉取全量敏感词并聚合为单一列表。
  ///
  /// 根据每页响应的 `hasMore` 循环翻页（offset += 本页实际返回词数），直到取完。
  /// 单页大小 [pageSize]（默认 500），由服务端上限约束。
  ///
  /// 防御：当某页返回空词且 `hasMore=true` 时立即 break，避免与服务端分页契约
  /// 不一致导致的死循环。
  Future<List<String>> downloadAll({int pageSize = 500}) async {
    final words = <String>[];
    var offset = 0;
    while (true) {
      final resp = await _codec.sendRequest<SensitiveWordDownloadReq,
          SensitiveWordDownloadResp>(
        method: ApiMethods.sensitiveWordDownload,
        request: SensitiveWordDownloadReq(offset: offset, limit: pageSize),
        fromBuffer: SensitiveWordDownloadResp.fromBuffer,
      );
      words.addAll(resp.words);
      if (!resp.hasMore || resp.words.isEmpty) break;
      offset += resp.words.length;
    }
    return words;
  }

  /// 触发服务端重新拉取词库（管理员白名单接口）。
  ///
  /// 成功后由服务端 PUSH `SENSITIVE_WORD_UPDATED` 通知所有在线客户端重新下载。
  /// 错误传播铁律：用 [GrpcCodec.sendRequest]（code≠200 时抛 [AppException]）显式
  /// 抛出，由调用方（管理界面）捕获并展示，不静默吞掉；本地重载失败不影响服务端侧
  /// 的敏感词脱敏/拒绝策略兜底。
  Future<void> reload() async {
    await _codec.sendRequest<SensitiveWordReloadReq, SensitiveWordReloadResp>(
      method: ApiMethods.sensitiveWordReload,
      request: SensitiveWordReloadReq(),
      fromBuffer: SensitiveWordReloadResp.fromBuffer,
    );
  }
}
