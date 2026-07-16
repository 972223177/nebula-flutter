import 'dart:async';

import 'cancel_token.dart';
import 'grpc_response.dart';

/// Engine 侧缓冲的连接重建期请求。
///
/// `_connected == false` 时 send() 不立即拒绝，而是创建 [BufferedRequest]
/// 入队等待，连接恢复后 flush 到 Isolate 侧发送。
///
/// 超时由 [PendingPool] 统一管理——flush 后请求进入 30s 超时周期。
/// 连接断开时由 [_drainSendBuffer] 立即 complete 为 connectionReset。
class BufferedRequest {
  final Completer<GrpcResponse> completer;
  final String method;
  final List<int> requestBytes;
  final Map<String, String> metadata;
  final ReadOnlyCancelToken? cancelToken;

  BufferedRequest({
    required this.completer,
    required this.method,
    required this.requestBytes,
    required this.metadata,
    this.cancelToken,
  });
}
