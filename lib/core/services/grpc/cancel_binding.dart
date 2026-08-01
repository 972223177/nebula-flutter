import 'dart:async';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

/// 绑定取消信号到 [completer] 的共享骨架。
///
/// 封装两条取消路径（[PendingPool] 已发等待响应 / [GrpcCaller] 缓冲期未发）共用的
/// 取消逻辑，消除重复：
/// - 注册 [CancelToken.whenCancel] 监听
/// - 捕获回调内与注册过程的异常（避免冒泡到 PendingPool/Caller 调用方）
/// - `!isCompleted` 守卫（防止 TTL 超时 / drain 已 complete 后二次 complete 抛 StateError）
/// - cancel 后以 [GrpcErrorCode.requestCancelled] 完成 completer（resolve 而非永久 pending）
///
/// 两处仅 [onCancelled] 不同：
/// - PendingPool：标记 `_lateWindow` + 移除 pending/sentAt（避免晚到响应误报「未注册」）
/// - Caller buffer：从 `_sendBuffer` 移除（避免后续 flush 重发）
///
/// [logger] 用于记录回调异常，传 null 时使用默认 logger。
void bindCancel(
  CancelToken? token,
  Completer<GrpcResponse> completer, {
  required void Function() onCancelled,
  NebulaLogger? logger,
}) {
  if (token == null) return;
  final log = logger ?? const NebulaLogger('cancel_binding');

  token.whenCancel.then((_) {
    try {
      if (!completer.isCompleted) {
        onCancelled();
        completer.complete(
          const GrpcResponse(
            code: GrpcErrorCode.requestCancelled,
            message: '请求已取消',
          ),
        );
      }
    } catch (e, st) {
      log.error('cancel 回调执行失败: $e', error: e, stackTrace: st);
    }
  }).catchError((Object e, StackTrace st) {
    log.error('cancelToken whenCancel 异常: $e', error: e, stackTrace: st);
  });
}
