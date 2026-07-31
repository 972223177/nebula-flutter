import 'dart:async';

import 'package:uuid/uuid.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';

/// 待处理请求池。
///
/// 职责：
/// - 注册请求（生成 requestId + 绑定 30s 超时）
/// - 响应匹配完成
/// - 断连时排空所有 pending（避免傻等超时）
/// - 重连后的晚到响应清理窗口
///
/// 消除 GrpcCaller 中三处重复的 pending drain 逻辑。
class PendingPool {
  static final _log = const NebulaLogger('PendingPool');
  static final _uuid = const Uuid();

  // 请求超时 / 晚到窗口统一来自 ConnectionConfig，保持单事实源。

  final _pending = <String, Completer<GrpcResponse>>{};
  final _sentAt = <String, DateTime>{};

  /// 晚到响应清理定时器（重连成功后启动）。
  Timer? _lateTimer;

  /// 已被 forceComplete 的 requestId 集合，用于区分钟到响应 vs 从未注册。
  final _lateWindow = <String>{};

  /// 正在运行的请求数。
  int get size => _pending.length;

  /// 注册一个请求，返回 requestId。
  ///
  /// 自动绑定 30s 超时：超时未完成则自动 complete [GrpcErrorCode.requestTimeout] + 移除。
  ///
  /// 通过 [cancelToken] 支持主动取消：token.cancel() 后移除 Completer + 清理 Timer，
  /// 并以 [GrpcErrorCode.requestCancelled] 完成 completer —— Future 被 resolve，
  /// 上层通过 `token.isCancelled` 守卫跳过结果处理。不 complete 会导致调用方的
  /// `await` 链永久挂起（详见 CancelScope 文档中的分析）。
  String register(Completer<GrpcResponse> completer, {CancelToken? cancelToken}) {
    final id = _uuid.v4();
    _pending[id] = completer;
    // 用 serverClock.now() 替代 DateTime.now():客户端时钟错乱会让
    // RPC 一直未超时(用户改时间往前调)或提前超时(往后调)。
    _sentAt[id] = serverClock.now();

    final timeout = Timer(ConnectionConfig.requestTimeout, () {
      if (!completer.isCompleted) {
        // 标记为"已 forceComplete":服务端晚到的响应走 _lateWindow 分支
        // 正确分类为"窗口过期后晚到响应",避免误报"未注册的响应"。
        _lateWindow.add(id);
        _pending.remove(id);
        _sentAt.remove(id);
        completer.complete(
          const GrpcResponse(code: GrpcErrorCode.requestTimeout, message: '请求超时'),
        );
      }
    });

    void onDone() {
      timeout.cancel();
      _pending.remove(id);
      _sentAt.remove(id);
    }

    completer.future.whenComplete(onDone);

    if (cancelToken != null) {
      // whenCancel 回调必须显式捕获异常：CancelToken 触发后 onDone() 内部如抛错
      // （例如 dispose 后的 Map 访问），未捕获会冒泡到 PendingPool 调用方，
      // 影响整个 gRPC 通道稳定性。
      cancelToken.whenCancel.then((_) {
        try {
          if (!completer.isCompleted) {
            // 标记为"已 forceComplete":服务端晚到的响应仍需走 _lateWindow 分支
            // 正确分类。同时 complete completer,避免调用方 await 永久挂起。
            // onDone() 先行清理 _pending/_sentAt,因此后续晚到响应走 _lateWindow 分支。
            _lateWindow.add(id);
            onDone();
            completer.complete(
              const GrpcResponse(code: GrpcErrorCode.requestCancelled, message: '请求已取消'),
            );
          }
        } catch (e, st) {
          _log.error('cancelToken 回调执行失败: $e', error: e, stackTrace: st);
        }
      }).catchError((Object e, StackTrace st) {
        _log.error('cancelToken whenCancel 异常: $e', error: e, stackTrace: st);
      });
    }

    return id;
  }

  /// 用 requestId 匹配并完成 pending 请求。
  ///
  /// 返回 true 表示匹配成功，false 表示 requestId 未找到（晚到响应）。
  /// **服务端必须回传 requestId**，空串匹配直接 warning 丢弃——FIFO 兜底
  /// 在乱序响应时会导致响应与请求错误绑定（C-2），已移除。
  bool complete(String requestId, GrpcResponse response) {
    if (requestId.isEmpty) {
      _log.warning('服务端未回传 requestId，丢弃响应');
      return false;
    }

    final completer = _pending.remove(requestId);
    _sentAt.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      // 及时响应:同时移出 _lateWindow(forceComplete 路径已 add 过一次),
      // 保证 set 不累积 UUID。
      _lateWindow.remove(requestId);
      completer.complete(response);
      return true;
    }

    // 区分:forceComplete 后晚到 vs 从未注册。
    // 命中 _lateWindow 后移除,避免同一 forceComplete id 多次晚到导致 set 累积。
    if (_lateWindow.contains(requestId)) {
      _lateWindow.remove(requestId);
      _log.warning('收到窗口过期后晚到响应: requestId=$requestId, code=${response.code}');
    } else {
      _log.warning('收到未注册的响应: requestId=$requestId');
    }
    return false;
  }

  /// 从 isolate 来的错误事件中完成指定 requestId 的 pending。
  ///
  /// 与 30s 超时、cancelToken 取消相同,forceComplete 后必须把 id 加入 [_lateWindow],
  /// 否则服务端晚到的响应会被误报为"未注册"。
  bool completeError(String requestId, String message, {int? grpcStatusCode}) {
    final completer = _pending.remove(requestId);
    _sentAt.remove(requestId);
    if (completer != null && !completer.isCompleted) {
      _lateWindow.add(requestId);
      completer.complete(
        GrpcResponse(
          code: GrpcErrorCode.internalError,
          message: message,
          grpcStatusCode: grpcStatusCode,
        ),
      );
      return true;
    }
    return false;
  }

  /// 排空所有 pending 请求，统一返回 [message]。
  ///
  /// 用于连接断开、forceReconnect、isolate 清理等场景。
  /// 返回排空的请求数量。
  ///
  /// 与其他三条 forceComplete 路径一致，排空前将 requestId 加入 [_lateWindow]，
  /// 确保后续服务端晚到的响应走"窗口过期后晚到响应"分支，避免误报为"未注册"。
  int drain(String message, {int? grpcStatusCode}) {
    final count = _pending.length;
    for (final entry in _pending.entries) {
      if (!entry.value.isCompleted) {
        _lateWindow.add(entry.key);
        entry.value.complete(
          GrpcResponse(
            code: GrpcErrorCode.connectionReset,
            message: message,
            grpcStatusCode: grpcStatusCode,
          ),
        );
      }
    }
    _pending.clear();
    _sentAt.clear();
    _log.info('排空 $count 个 pending 请求: $message');
    return count;
  }

  /// 重连成功后启动晚到响应清理窗口。
  ///
  /// 重连成功后旧 pending 可能收到晚到响应，设置 30s 窗口，
  /// 超时未到则强制完成。
  ///
  /// 同时清理上一轮连接的 [_lateWindow] 残留（包括 [drain]、超时、
  /// cancelToken 等 forceComplete 路径遗留的 id）。新连接建立后，
  /// 上一轮的晚到 id 已无意义，若响应再次到达应视为"未注册"。
  void startLateWindow() {
    _lateTimer?.cancel();
    _lateWindow.clear();
    if (_pending.isEmpty) return;
    _lateTimer = Timer(ConnectionConfig.lateResponseWindow, () {
      _lateTimer = null;
      // 晚到窗口:用 serverClock 计算 sentAt 至今的"真实"耗时。
      final now = serverClock.now();
      final expired = <String>[];
      _sentAt.forEach((id, sentAt) {
        if (now.difference(sentAt) >= ConnectionConfig.lateResponseWindow) {
          expired.add(id);
        }
      });
      for (final id in expired) {
        final completer = _pending.remove(id);
        _sentAt.remove(id);
        _lateWindow.add(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(
            const GrpcResponse(code: GrpcErrorCode.lateResponseExpired, message: '重连后未在窗口内收到响应'),
          );
        }
      }
    });
  }

  /// 取消晚到响应窗口定时器（断连/清理时）。
  ///
  /// 注意：不清理 [_lateWindow]。[_lateWindow] 由 [drain] 写入、
  /// 由 [startLateWindow] 在新连接周期开始时清理，
  /// 确保 drain 排空的 id 在应答晚到时能被正确分类。
  void cancelLateWindow() {
    _lateTimer?.cancel();
    _lateTimer = null;
  }

  /// 彻底清理（dispose）。
  void dispose() {
    cancelLateWindow();
    drain('连接已断开');
  }
}
