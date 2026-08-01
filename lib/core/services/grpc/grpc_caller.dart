import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/buffer_overflow_bus.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_connection.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';
import 'package:nebula_flutter/core/services/grpc/pending_pool.dart';

/// gRPC 分发层（Phase 23 ENGINE-SPLIT — Plan-2, 方案 X）。
///
/// ## 双层职责
/// ```
/// GrpcCodec（序列化）→ GrpcCaller（分发, Plan-2）→ GrpcConnection（连接, Plan-1）→ GrpcIsolate（网络）
///        ├── PendingPool       ├── channel + Isolate 生命周期
///        ├── sendBuffer        ├── 重连编排 (GrpcReconnectHandler)
///        ├── _subscribers      ├── 4 connection state Stream
///        ├── 3 inbound ctrl    └── 3 inbound typed Stream (方案 X)
///        └── method 路由
/// ```
///
/// ## 方案 X — Caller 主动订阅 Connection 的 typed Stream (D-01/D-17)
/// - Connection 内部 switch 分流 typed events 后 add 到 **Connection 自己** 的私有 controller,
///   公开 3 个 typed Stream getter (`onResponseEvent` / `onDecodedPushEvent` / `onErrorEvent`)。
/// - Caller 在构造时 `connection.onXxxEvent.listen(...)` 订阅, 收到事件后 add 到
///   **Caller 自己** 的私有 3 个 inbound controller, 然后暴露同样的 3 个 Stream getter。
///
/// ## 单向依赖 (D-17)
/// Caller 持 Connection 引用 + 3 个 StreamSubscription;Connection 不知道 Caller 存在。
/// Connection 销毁 → Stream 自动 close → Caller 订阅收到 done 事件 → Caller 自身清理。
///
/// ## D-04 守门 + 自管 buffer
/// `send()` → `if (connection.isConnected) connection.sendImmediately(...)` else `_sendBuffer.enqueue(...)`。
///
/// ## D-06 Caller 订阅 connection.onConnectionEvent 联动 drain/flush
/// `_onConnectionEvent(ConnectionStateEvent)`: disconnected/error/fatal →
/// `_handleDisconnect(event.grpcStatusCode)`（`_pool.drain` 用事件自带码 + drain
/// `_sendBuffer`）；connected → `_flushSendBuffer()`。断连的 gRPC 码由 error 事件
/// 直接携带（disconnected 事件本身不带码，纯断连场景也无码可带），不依赖任何跨事件
/// 暂存字段。
///
/// ## D-07 push 订阅 Caller 零动作
/// `subscribe(int eventType)` 只做 demux (返回 `_subscribers[eventType]!.stream`);
/// 内部 `onDecodedPushEvent.listen` 收到 `DecodedPushEvent` 后按 eventType add 到对应 `_subscribers[eventType]`。
///
/// ## D-21 buffer 行为零变更
/// sendBuffer 仍为 List + cancelToken skip + drain fallback;行为与 Plan-1 前完全等价。
class GrpcCaller {
  static final _log = const NebulaLogger('GrpcCaller');

  /// 单次请求最大字节数（5 MB），与 Connection / Plan-1 GrpcConnection 保持一致。
  static const int _maxRequestBytes = 5 * 1024 * 1024;

  /// method 名称格式校验：仅允许 `模块/方法`（支持 camelCase）。
  static final RegExp _methodPattern = RegExp(r'^[a-zA-Z_]+/[a-zA-Z_]+$');

  // ── 依赖 (D-17 单向依赖) ──

  /// 连接层 facade — Connection 不感知 Caller 存在 (D-17)。
  final GrpcConnection _connection;

  /// token 读取源回调 (D-08 两层各持)。
  /// flush buffer 时实时拉取最新 token;token 持久化在 TokenManager 中。
  final String? Function() _getToken;

  /// PendingPool 当前大小（Phase 27 D-04: 供 ConnectionMetricsNotifier 轮询）。
  int get pendingPoolSize => _pool.size;

  /// sendBuffer 当前大小（Phase 27 D-04: 供 ConnectionMetricsNotifier 轮询）。
  int get bufferSize => _sendBuffer.length;

  // ── 自有状态 (Plan-2 阶段完整迁入, 不再通过 _connection.xxx 共享) ──

  /// 请求-响应匹配池 (D-21 行为零变更, 仅位置迁移)。
  final PendingPool _pool = PendingPool();

  /// 未连接时缓冲的请求队列 (D-21 行为零变更, FIFO 用 Queue;
  /// removeFirst 为 O(1) 摊销, 优于 List.removeAt(0) 的 O(n) 搬移)。
  final Queue<BufferedRequest> _sendBuffer = Queue<BufferedRequest>();

  /// push 订阅 demux 表: eventType → 广播 controller (D-07 push 零动作)。
  final Map<int, StreamController<List<int>>> _subscribers = {};

  // ── 私有 3 inbound controller (D-01/D-20, Caller 自持) ──

  final StreamController<ResponseEvent> _responseEventController =
      StreamController<ResponseEvent>.broadcast();

  final StreamController<DecodedPushEvent> _pushEventController =
      StreamController<DecodedPushEvent>.broadcast();

  final StreamController<ErrorEvent> _errorEventController =
      StreamController<ErrorEvent>.broadcast();

  // ── 3+1 StreamSubscription (方案 X 关键字段 — Caller 主动订阅) ──

  late final StreamSubscription<ResponseEvent> _responseSub;
  late final StreamSubscription<DecodedPushEvent> _pushSub;
  late final StreamSubscription<ErrorEvent> _errorSub;
  late final StreamSubscription<ConnectionStateEvent> _eventSub;

  /// 幂等 dispose 守卫 (D-18)。
  bool _disposed = false;

  // ── Phase 24.5 边界保护 (D-01~D-09a) ──
  final int _maxBufferSize;
  final Duration _bufferTtl;
  final BufferOverflowStrategy _overflowStrategy;
  Timer? _ttlTimer;

  // ════════════════════════════════════════════════════════════════
  // 构造
  // ════════════════════════════════════════════════════════════════

  GrpcCaller({
    required this._connection,
    required this._getToken,
    this._maxBufferSize = ConnectionConfig.maxBufferSize,
    this._bufferTtl = ConnectionConfig.bufferTtl,
    this._overflowStrategy = BufferOverflowStrategy.rejectNew,
  }) {
    // 构造末尾同步启动 4 个订阅 (D-08/D-17/D-01)。
    // 失败时回滚已建 subscription 避免泄漏 (Pitfall #6)：catch 用 subs 列表只 cancel
    // 已成功建立的订阅——此时 late final 字段可能尚未全部初始化，不能调 _cancelAll
    // 实例方法（会触 LateInitializationError）。
    // 注: Dart 自动剥离 `_` 前缀,外部调用仍用 `connection:` / `getToken:`。
    // subs 在 try 外声明,供 catch 回滚已建立的订阅（此时 late final 字段可能未全初始化）。
    final subs = <StreamSubscription<dynamic>>[];
    try {
      _responseSub = _connection.onResponseEvent.listen(_onResponseEvent);
      subs.add(_responseSub);
      _pushSub = _connection.onDecodedPushEvent.listen(_onPushEvent);
      subs.add(_pushSub);
      _errorSub = _connection.onErrorEvent.listen((e) {
        // ErrorEvent 携带 requestId（来自 SendRequestCommand），匹配 Caller 的
        // PendingPool 并立即 complete 返回错误，避免用户等 30s 超时。
        // 与 _onResponseEvent 的 complete 链路对称（此前 Plan-2 迁移遗漏）。
        if (e.requestId != null) {
          _pool.completeError(
            e.requestId!,
            e.message,
            grpcStatusCode: e.grpcStatusCode,
          );
        }
        _errorEventController.add(e);
      });
      subs.add(_errorSub);
      // 统一订阅详细连接事件流（ConnectionStateEvent 自带 gRPC 状态码）：
      // connected → _flushSendBuffer；disconnected/error/fatal → 用事件自带码 drain。
      // 不再单独订阅 bool 流 onConnectionStateChanged（其不含码，且职责已能被
      // onConnectionEvent 覆盖，避免双流重复处理 connected）。
      _eventSub = _connection.onConnectionEvent.listen(_onConnectionEvent);
      subs.add(_eventSub);
    } catch (e, st) {
      _log.error('GrpcCaller 构造失败: $e', error: e, stackTrace: st);
      // 真实回滚：cancel 已成功建立的订阅，避免泄漏（Caller 实例可能在 facade
      // 持有下继续存活，不会因"无引用"被 GC 自然清理）。
      _cancelAll(subs);
      rethrow;
    }
  }

  /// 取消一组订阅（构造失败回滚 + dispose 复用）。
  ///
  /// 纯 cancel 逻辑，不含任何状态判断——调用方负责确保传入的订阅已初始化。
  /// 构造 catch 传 [subs] 局部列表（只含成功建立的，规避 late final 未初始化）；
  /// dispose 传 4 个实例字段（此时已 fully constructed）。
  /// 不 await cancel 的 Future——fire-and-forget 即可，无副作用。
  void _cancelAll(Iterable<StreamSubscription<dynamic>> subs) {
    for (final s in subs) {
      s.cancel();
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 公开方法
  // ════════════════════════════════════════════════════════════════

  /// 发送请求并返回 [GrpcResponse]。
  ///
  /// 守门逻辑 (D-04):
  /// - 已连接 → `connection.sendImmediately(method, requestId, bytes, metadata)`, 注册 [PendingPool]
  ///   条目等响应。
  /// - 未连接 → `_sendBuffer.enqueue(BufferedRequest)`,等待连接恢复后 flush。
  ///
  /// 用户主动操作触发立即重连（不重置退避预算，见 userPokeReconnect）。
  /// 仅当 metadata 已包含 `authorization` 时才刷新为最新 token (D-04)。
  Future<GrpcResponse> send(
    String method,
    List<int> requestBytes, {
    Map<String, String> metadata = const {},
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) {
    // 前置校验：非法 method / 超大请求 → 同步返回错误，不入缓冲也不发。
    final invalid = _validateRequest(method, requestBytes);
    if (invalid != null) return Future.value(invalid);

    // 分支编排：未连接走缓冲、已连接走即时派发。
    if (!_connection.isConnected) {
      return _enqueueBuffered(
        method,
        requestBytes,
        metadata: metadata,
        cancelToken: cancelToken,
        priority: priority,
      );
    }
    return _dispatchImmediate(
      method,
      requestBytes,
      metadata: metadata,
      cancelToken: cancelToken,
    );
  }

  /// 前置校验：返回 null 表示通过；否则返回应直接回传给调用方的错误响应。
  GrpcResponse? _validateRequest(String method, List<int> requestBytes) {
    if (!_methodPattern.hasMatch(method)) {
      _log.warning('send() 拒绝非法 method: "$method"');
      return const GrpcResponse(
        code: GrpcErrorCode.invalidRequest,
        message: '非法请求',
      );
    }
    if (requestBytes.length > _maxRequestBytes) {
      _log.warning(
        'send() 拒绝超大请求: method=$method, bytes=${requestBytes.length}',
      );
      return GrpcResponse(
        code: GrpcErrorCode.requestTooLarge,
        message: '请求过大: ${requestBytes.length} bytes（上限 $_maxRequestBytes）',
      );
    }
    return null;
  }

  /// 未连接分支：缓冲请求 + 触发重连，返回调用方 await 的 future。
  Future<GrpcResponse> _enqueueBuffered(
    String method,
    List<int> requestBytes, {
    required Map<String, String> metadata,
    CancelToken? cancelToken,
    required RequestPriority priority,
  }) {
    // Isolate 未启动，缓冲请求无处可去（会永久挂起），直接返回错误。
    if (_connection.isolate == null) {
      return Future.value(
        const GrpcResponse(
          code: GrpcErrorCode.internalError,
          message: '连接未初始化',
        ),
      );
    }
    _log.warning('send() 连接未就绪: method=$method → 缓冲等待');
    _connection.reconnectHandler.userPokeReconnect();

    final completer = Completer<GrpcResponse>();

    // D-02/D-03: 溢出检查（在 cancelToken 注册前，避免 rejectNew 时无效回调）
    final overflow = _handleBufferOverflow(method);
    if (overflow != null) return Future.value(overflow);

    // 挂载取消回调：请求仍在缓冲区（尚未发出）时 cancel，仅从 _sendBuffer
    // 移除并让 completer 永远 pending —— 调用方已 cancel 不会再关心结果。
    // 注意：此处**有意**与 PendingPool 不同（PendingPool 会 complete(requestCancelled)
    // 让 Future 被 resolve），因为缓冲期请求尚未发出、无响应可对应，complete 反而
    // 会让缺少 isCancelled 守卫的调用方误把取消当成成功结果处理。
    if (cancelToken != null) {
      cancelToken.whenCancel
          .then((_) {
            _sendBuffer.removeWhere((r) => r.completer == completer);
          })
          .catchError((Object e, StackTrace st) {
            _log.error(
              'send() buffer cancel 回调异常: $e',
              error: e,
              stackTrace: st,
            );
          });
    }

    _ensureTtlTimer(); // D-09a: 懒启动 TTL Timer
    _sendBuffer.add(
      BufferedRequest(
        completer: completer,
        method: method,
        requestBytes: requestBytes,
        metadata: metadata,
        cancelToken: cancelToken,
        priority: priority,
      ),
    );
    return completer.future;
  }

  /// 缓冲区溢出处理：返回 null 表示未溢出、继续入队；否则返回应直接回传的错误响应。
  GrpcResponse? _handleBufferOverflow(String method) {
    if (_sendBuffer.length < _maxBufferSize) return null;

    if (_overflowStrategy == BufferOverflowStrategy.rejectNew) {
      _log.warning('send() 缓冲区已满 ($_maxBufferSize) -> rejectNew');
      // §3 W2 修复：emit 到 BufferOverflowBus，让 ConnectionMetricsNotifier
      // 累加 bufferOverflowRejectCount（DebugToolFab 展示 + 业务可观测性）。
      BufferOverflowBus.emit(BufferOverflowKind.rejectNew);
      return const GrpcResponse(
        code: GrpcErrorCode.bufferFull,
        message: '缓冲区已满',
      );
    }

    final oldest = _sendBuffer.removeFirst();
    if (!oldest.completer.isCompleted) {
      oldest.completer.complete(
        const GrpcResponse(
          code: GrpcErrorCode.connectionReset,
          message: '缓冲区溢出，丢弃最老请求',
        ),
      );
    }
    _log.info('send() 缓冲区已满 -> dropOldest, 丢弃: ${oldest.method}');
    // §3 W2 修复：emit dropOldest 到 metrics 总线。
    BufferOverflowBus.emit(BufferOverflowKind.dropOldest);
    return null;
  }

  /// 已连接分支：刷新 token + 哨兵检查 + 注册 pending + 即时派发，返回调用方 await 的 future。
  Future<GrpcResponse> _dispatchImmediate(
    String method,
    List<int> requestBytes, {
    required Map<String, String> metadata,
    CancelToken? cancelToken,
  }) {
    // ── 刷新 token（仅当上层已注入 authorization 时才更新为最新） ──
    final hasToken =
        metadata[ApiMethods.authorizationHeader]?.isNotEmpty == true;
    final token = _getToken();
    final effectiveMetadata = (token != null && token.isNotEmpty && hasToken)
        ? <String, String>{
            ...metadata,
            ApiMethods.authorizationHeader: token,
          }
        : metadata;

    // ── Isolate 未就绪 → 立即拒绝 ──
    if (_connection.isolateSendPort == null) {
      _log.warning('send() Isolate 未就绪: method=$method');
      return Future.value(
        const GrpcResponse(
          code: GrpcErrorCode.internalError,
          message: '连接已断开',
        ),
      );
    }

    // ── 注册 pending + 30s 超时 ──
    final completer = Completer<GrpcResponse>();
    final requestId = _pool.register(completer, cancelToken: cancelToken);

    // 通过 connection.sendImmediately 通用 API 派发 (D-15 方案 A, Plan-4 启用)。
    _connection.sendImmediately(
      requestId: requestId,
      method: method,
      requestBytes: requestBytes,
      metadata: effectiveMetadata,
    );

    return completer.future;
  }

  /// 订阅推送事件 (D-07 push 零动作)。
  ///
  /// Caller 不向 isolate 发 SubscribeCommand (server session 维度维护);
  /// 仅在 client 端按 eventType 做 demux。返回 `_subscribers[eventType]` 的广播流。
  Stream<List<int>> subscribe(int eventType) {
    if (!_subscribers.containsKey(eventType)) {
      _subscribers[eventType] = StreamController<List<int>>.broadcast();
    }
    return _subscribers[eventType]!.stream;
  }

  /// 主动排空缓冲队列 — 由外部调用方在 forceReconnect 场景调用。
  ///
  /// Plan-1 行为: `_reconnectHandler.drainBuffer('连接重置')` 同步排空所有
  /// buffered request, 自动触发 [_handleDisconnect] 排空 pool + sendBuffer。
  ///
  void drainSendBufferForForceReconnect() {
    _drainSendBuffer('连接重置');
  }

  // ════════════════════════════════════════════════════════════════
  // 公开 Stream getter (Caller 内部 inbound controller 暴露)
  // ════════════════════════════════════════════════════════════════

  Stream<ResponseEvent> get onResponseEvent => _responseEventController.stream;
  Stream<DecodedPushEvent> get onPushEvent => _pushEventController.stream;
  Stream<ErrorEvent> get onErrorEvent => _errorEventController.stream;

  // ════════════════════════════════════════════════════════════════
  // 公开 dispose (D-18 Riverpod 反向构造顺序)
  // ════════════════════════════════════════════════════════════════

  /// 销毁 Caller。
  ///
  /// D-18 dispose 流程 (5 步):
  /// 1. cancel 4 个订阅 (_responseSub / _pushSub / _errorSub / _eventSub)，复用
  ///    [_cancelAll]（与构造失败回滚同一逻辑）
  /// 2. drain pool (Future 不挂起)
  /// 3. close 3 inbound controller
  /// 4. close _subscribers controllers + clear + mark _disposed
  ///
  /// 注: 不调 _connection.dispose() — Connection 由 grpcConnectionProvider
  /// 自己的 `ref.onDispose` 处理 (D-18 反向构造顺序, Riverpod 自动保证 Caller 先 dispose)。
  ///
  /// 幂等: `_disposed` 守卫重复调用直接 return。
  /// TTL 周期扫描 (D-01): 移除 bufferedAt + bufferTtl 已过期的条目。
  /// 每 5s 由 Timer.periodic 调用。过期条目 complete connectionReset。
  void _scanTtl(Timer timer) {
    if (_sendBuffer.isEmpty) {
      // buffer 已空（flush/drain 后），取消 Timer 避免空转
      _ttlTimer?.cancel();
      _ttlTimer = null;
      return;
    }
    final now = DateTime.now();
    final expired = <BufferedRequest>[];
    _sendBuffer.removeWhere((req) {
      if (now.difference(req.bufferedAt) >= _bufferTtl) {
        expired.add(req);
        return true;
      }
      return false;
    });
    if (expired.isNotEmpty) {
      _log.info(
        'TTL 扫描: 移除 ${expired.length} 个过期缓冲请求 (${_bufferTtl.inSeconds}s)',
      );
      for (final req in expired) {
        if (!req.completer.isCompleted) {
          req.completer.complete(
            GrpcResponse(
              code: GrpcErrorCode.connectionReset,
              message: '缓冲请求超时(${_bufferTtl.inSeconds}s)',
            ),
          );
        }
      }
    }
  }

  /// 懒启动 TTL Timer（首次 buffer 请求时启动，避免构造时泄漏）。
  void _ensureTtlTimer() {
    if (_ttlTimer != null) return;
    _ttlTimer = Timer.periodic(const Duration(seconds: 5), _scanTtl);
  }

  /// 手动触发 TTL 扫描（W1: 测试用，避免 6s 等待）。
  @visibleForTesting
  void scanTtlNow() {
    _scanTtl(
      _ttlTimer ?? Timer(const Duration(seconds: 0), () {})
        ..cancel(),
    );
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _ttlTimer?.cancel();
    _ttlTimer = null;

    // 步骤 1: cancel 4 个订阅（复用 _cancelAll，与构造失败回滚同一逻辑）
    // 顺序保持语义: 先断事件入口 (_eventSub)，再断 3 个 inbound 数据订阅。
    _cancelAll([_eventSub, _responseSub, _pushSub, _errorSub]);

    // 步骤 3: drain pool + sendBuffer
    // 行为与 Plan-1 Connection._cleanupIsolate 等价:
    // - pool 排空消息 = '连接已断开' (Connection 旧逻辑使用此消息)
    // - sendBuffer 排空消息 = '连接已断开' (与 _reconnectHandler.drainBuffer 一致)
    // 保证 pending_buffer_test.dart 中 'dispose 排空 buffer' / 'forceReconnect 排空 buffer'
    // 等行为兼容性。
    _pool.drain('连接已断开');
    _drainSendBuffer('连接已断开');

    // 步骤 4: close 3 inbound controller
    await _responseEventController.close();
    await _pushEventController.close();
    await _errorEventController.close();

    // 步骤 5: close _subscribers controllers + clear
    for (final c in _subscribers.values) {
      await c.close();
    }
    _subscribers.clear();
  }

  // ════════════════════════════════════════════════════════════════
  // 私有 — 方案 X inbound 事件处理
  // ════════════════════════════════════════════════════════════════

  /// Push 事件 demux (D-04 Caller 内部 demux + D-07 push 零动作)。
  ///
  /// 收到 [DecodedPushEvent] 后按 `event.eventType` add 到对应 `_subscribers[eventType]`。
  void _onPushEvent(DecodedPushEvent event) {
    final controller = _subscribers[event.eventType];
    if (controller != null && !controller.isClosed) {
      controller.add(event.data);
    }
    // 同时转发到 Caller 的 pushEventController, 供外部 listen (e.g. Codec)。
    if (!_pushEventController.isClosed) {
      _pushEventController.add(event);
    }
  }

  /// 收到 [ResponseEvent]: 用 [ResponseEvent.requestId] 匹配自有 [PendingPool]
  /// 中登记的 completer,完成这次直接发送的请求。
  ///
  /// Plan-2 将 [PendingPool] 迁入 Caller 后,此响应消费链路在重构中遗漏 ——
  /// 此前事件只被转发到 [_responseEventController] 却无消费方去 complete 池,
  /// 导致所有经 [send] (login 等 GrpcCodec 流量) 的请求永远等不到匹配,
  /// 30s 后超时 (code=1008),而服务端已成功处理并返回。
  void _onResponseEvent(ResponseEvent event) {
    _pool.complete(
      event.requestId,
      GrpcResponse(
        code: event.code,
        message: event.message,
        resultBytes: event.resultBytes,
      ),
    );
    // 保持 onResponseEvent 公开流可用 (向后兼容潜在订阅者)。
    if (!_responseEventController.isClosed) {
      _responseEventController.add(event);
    }
  }

  /// 连接状态事件分发（D-06，订阅 [Connection.onConnectionEvent]）:
  /// - [ConnectionStateType.connected] → 冲刷 `_sendBuffer` 中的请求
  /// - [ConnectionStateType.disconnected] / [ConnectionStateType.error] /
  ///   [ConnectionStateType.fatal] → 用本次断连事件自带的 gRPC 状态码
  ///   [_handleDisconnect] 排空 pending 请求（`_pool.drain` + drain `_sendBuffer`）。
  ///
  /// 断连码来自 [ConnectionStateEvent.grpcStatusCode] 本身（#2 透传）：仅 [error] 事件
  /// 携带码（[GrpcIsolate._onError] 直接提取），disconnected 事件本身不带码——若先经
  /// error 已 drain 过则 `_pending` 已空，纯断连则本就无码可带。使 [ErrorMapper] 在
  /// error 路径把 pending 映射为 [NetworkException]（传输层错误，如 UNAVAILABLE）而非
  /// [ServerException]；disconnected 带 null 时 drain 走默认降级路径。caller 与 isolate
  /// 均不跨事件暂存"最近一次断连码"，彻底杜绝陈旧码泄漏 / 主动重连误标。`_sendBuffer`
  /// drain 消息与 Plan-1 前行为等价（`'连接断开'`），保证 pending_buffer_test.dart
  /// 行为兼容性。
  void _onConnectionEvent(ConnectionStateEvent event) {
    if (event.type == ConnectionStateType.error ||
        event.type == ConnectionStateType.disconnected ||
        event.type == ConnectionStateType.fatal) {
      _handleDisconnect(event.grpcStatusCode);
    } else if (event.type == ConnectionStateType.connected) {
      _flushSendBuffer();
    }
  }

  void _handleDisconnect(int? grpcStatusCode) {
    _pool.drain('Caller 连接断开', grpcStatusCode: grpcStatusCode);
    _drainSendBuffer('连接断开');
  }

  /// 排空 `_sendBuffer`: 连接断开 / fatal 路径。
  ///
  /// 行为与 Plan-1 GrpcReconnectHandler.drainBuffer 完全等价;
  /// 所有 buffered request 的 断连（[ConnectionStateEvent] disconnected/error/fatal）
  /// 自动触发 [_handleDisconnect] 排空 pool + sendBuffer。
  void _drainSendBuffer(String message) {
    if (_sendBuffer.isEmpty) return;
    _log.info(
      'Caller drainSendBuffer: 排空 ${_sendBuffer.length} 个缓冲请求: $message',
    );
    while (_sendBuffer.isNotEmpty) {
      final req = _sendBuffer.removeFirst();
      if (!req.completer.isCompleted) {
        req.completer.complete(
          GrpcResponse(code: GrpcErrorCode.connectionReset, message: message),
        );
      }
    }
  }

  /// 冲刷 `_sendBuffer`: 连接恢复后调用。
  ///
  /// 行为零变更 (D-21):
  /// - `_sendBuffer.isEmpty` → return
  /// - `connection.isolateSendPort == null` → drain fallback (`'Isolate 未就绪'`)
  /// - cancelToken 已取消 → 跳过该 buffered request
  /// - 正常路径: register pool + sendImmediately 派发
  void _flushSendBuffer() {
    if (_sendBuffer.isEmpty) return;
    if (_connection.isolateSendPort == null) {
      _log.warning('_flushSendBuffer: Isolate 未就绪，排空 buffer');
      _drainSendBuffer('Isolate 未就绪');
      return;
    }
    // D-05: 优先级排序 (critical 先, 同优先级 FIFO)
    final critical = _sendBuffer
        .where((r) => r.priority == RequestPriority.critical)
        .toList();
    final normal = _sendBuffer
        .where((r) => r.priority == RequestPriority.normal)
        .toList();
    _sendBuffer
      ..clear()
      ..addAll(critical)
      ..addAll(normal);
    _log.info(
      'flushSendBuffer: 冲刷 ${_sendBuffer.length} 个缓冲请求 (critical: ${critical.length}, normal: ${normal.length})',
    );
    while (_sendBuffer.isNotEmpty) {
      final req = _sendBuffer.removeFirst();

      // 缓冲期间 cancelToken 已取消 → 跳过，不注册不 dispatch。
      if (req.cancelToken?.isCancelled == true) {
        _log.info('flushSendBuffer: 跳过已取消的缓冲请求: ${req.method}');
        continue;
      }

      // 缓冲请求从未真正发出（never-sent），flush 时一律重发即为「恰好一次」。
      // 参见 code_review_phase22-27_connection_analysis.md §5 统一设计。

      // 刷新 token（仅当原请求已携带 authorization 时才更新）
      final metadata = <String, String>{...req.metadata};
      final token = _getToken();
      if (token != null &&
          token.isNotEmpty &&
          req.metadata.containsKey(ApiMethods.authorizationHeader)) {
        metadata[ApiMethods.authorizationHeader] = token;
      }

      // 透传 cancelToken: PendingPool 的 cancelToken 回调会 complete
      // completer（而非只移除不 complete），因此 dispatch 后取消不会挂起。
      final requestId = _pool.register(
        req.completer,
        cancelToken: req.cancelToken,
      );
      _connection.sendImmediately(
        requestId: requestId,
        method: req.method,
        requestBytes: req.requestBytes,
        metadata: metadata,
      );
    }
  }
}
