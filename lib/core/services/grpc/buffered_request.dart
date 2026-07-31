import 'dart:async';

import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

/// 请求优先级（Phase 24.5 D-04）。
///
/// - [critical] = 用户感知操作（如 send message），flush 时优先发送
/// - [normal] = 其他所有请求，flush 时在 critical 之后发送
enum RequestPriority { critical, normal }

/// 缓冲区溢出策略（Phase 24.5 D-03）。
///
/// - [rejectNew] = 新请求立即返回 bufferFull，不丢已有请求
/// - [dropOldest] = 移除最老条目（complete connectionReset），腾出空间给新请求
enum BufferOverflowStrategy { rejectNew, dropOldest }

/// Caller 侧缓冲的连接重建期请求。
///
/// 未连接（`connection.isConnected == false`）时 send() 不立即拒绝，而是创建 [BufferedRequest]
/// 入队等待，连接恢复后 flush 到 Isolate 侧发送。
///
/// 超时由 [PendingPool] 统一管理--flush 后请求进入 30s 超时周期。
/// 连接断开时由 [_drainSendBuffer] 立即 complete 为 connectionReset。
///
/// Phase 24.5 边界保护（D-01~D-09a）：
/// - [bufferedAt] 记录入队时间，TTL Timer（60s）定期扫描过期条目
/// - [priority] 标记优先级，flush 时 critical 先发
class BufferedRequest {
  final Completer<GrpcResponse> completer;
  final String method;
  final List<int> requestBytes;
  final Map<String, String> metadata;
  final CancelToken? cancelToken;

  /// 请求优先级（D-04）。默认 [RequestPriority.normal]。
  final RequestPriority priority;

  /// 入队时间（D-08）。TTL Timer 据此判断是否过期（默认 60s）。
  final DateTime bufferedAt;

  BufferedRequest({
    required this.completer,
    required this.method,
    required this.requestBytes,
    required this.metadata,
    this.cancelToken,
    this.priority = RequestPriority.normal,
    DateTime? bufferedAt,
  }) : bufferedAt = bufferedAt ?? DateTime.now();
}
