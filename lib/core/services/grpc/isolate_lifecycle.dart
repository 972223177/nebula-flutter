import 'dart:async';
import 'dart:isolate';

import 'package:nebula_flutter/core/services/grpc/grpc_isolate.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_command.dart';

/// Isolate 生命周期管理：spawn / 握手 / 发送首连 ConnectCommand / 清理。
///
/// 从 [GrpcConnection] 抽出的独立子组件：持有 Isolate 句柄与 SendPort，
/// 暴露 [events] 流供 facade 订阅入站事件；握手帧（SendPort）内部消费，
/// 其余事件 forward 到 [events]。不感知连接状态机 / 重连策略 / 事件总线。
class IsolateLifecycle {
  final void Function(String) log;

  Isolate? _isolateHandle;
  SendPort? _isolateSendPort;
  ReceivePort? _isolateReceivePort;
  bool _startingIsolate = false;
  bool _disposed = false;
  late final StreamController<dynamic> _eventsController;

  IsolateLifecycle({required this.log}) {
    _eventsController = StreamController<dynamic>.broadcast();
  }

  /// 入站事件流（握手帧 SendPort 已被内部消费，不在此出现）。
  Stream<dynamic> get events => _eventsController.stream;

  Isolate? get isolate => _isolateHandle;
  SendPort? get sendPort => _isolateSendPort;

  /// 测试钩子：允许测试从外部注入一个 Isolate 句柄（由 [GrpcConnection.testIsolate] 委托）。
  void setTestIsolate(Isolate? value) => _isolateHandle = value;

  /// 启动 isolate：spawn + 握手 + 发送首连 ConnectCommand（建连 metadata 不含 token，
  /// token 仅由业务请求经 Envelope.Request.metadata 携带，符合服务端 per-request 鉴权粒度）。
  ///
  /// [metadataFactory] 建连 metadata 工厂，默认 [defaultConnectMetadataFactory]
  /// （空 map）。与 [GrpcReconnectHandler] 共用同一工厂类型，保证首连与重连
  /// 生成的连接级 metadata 一致；未来扩展（如设备唯一 key）只需在注入处提供
  /// 自定义工厂，不从此处硬编码。工厂为**同步**签名——若 metadata 源需要
  /// 异步初始化（如加密存储读设备 key），应在更早的启动阶段 await 完成、把
  /// 结果作为普通值注入工厂，而非每次建连都异步重读。
  ///
  /// 与 [GrpcConnection.connect] 原 `_startIsolate` 行为一致：
  /// 复用同一 ReceivePort 承载握手与业务事件；握手失败 / spawn 异常时
  /// 抛出异常交由 facade 处理（不在此处静默吞掉）。
  Future<void> start({
    required String host,
    required int port,
    ConnectMetadataFactory metadataFactory = defaultConnectMetadataFactory,
  }) async {
    if (_disposed) return;
    if (_startingIsolate || _isolateHandle != null) return;
    _startingIsolate = true;
    try {
      log(
        '启动 GrpcIsolate: host=$host, port=$port',
      );
      final receivePort = ReceivePort();
      _isolateReceivePort = receivePort;
      _isolateHandle = await Isolate.spawn(grpcIsolateMain, receivePort.sendPort);
      log('Isolate.spawn 完成');

      // ── 复用同一个 ReceivePort 同时承载"握手"和"业务事件" ──
      // 子 isolate 启动后第一帧发的就是自己的 SendPort，握手完成后才会推业务事件。
      // 这里用同一个 listener 区分：
      //   - SendPort 且 completer 未完成 → 握手帧，complete 后 await 退出
      //   - 其他所有事件 → 直接 forward 到 events 流（facade 订阅分发）
      final sendPortCompleter = Completer<SendPort>();
      receivePort.listen((msg) {
        if (!sendPortCompleter.isCompleted && msg is SendPort) {
          sendPortCompleter.complete(msg);
        } else if (!_eventsController.isClosed) {
          _eventsController.add(msg);
        }
      });

      _isolateSendPort = await sendPortCompleter.future;
      log('收到 isolate 的 SendPort');

      // 建连 metadata 由 metadataFactory 同步生成（默认空 map，不含 token）。
      // 服务端鉴权粒度是 per-request 而非 per-connection（建连 metadata 不校验），
      // token 仅由业务请求经 Envelope.Request.metadata 携带。若未来需连接级固定
      // metadata（如设备唯一 key），由注入的 metadataFactory 统一生成，与重连
      // 共用同一工厂，不从此处硬编码、不从旧快照搬运。工厂为同步签名，每次建连
      // 都会被调用，取值无需 await；性能约束与闭包捕获写法见 [ConnectMetadataFactory]
      // typedef 文档（禁止体内重算，静态值须启动阶段算好由闭包捕获）。
      final metadata = metadataFactory();
      log(
        '发送 ConnectCommand: host=$host, port=$port, '
        'metadataKeys=${metadata.keys.toList()}',
      );
      _isolateSendPort!.send(
        ConnectCommand(host: host, port: port, metadata: metadata),
      );
      log('ConnectCommand 已发送（等待 ready + PONG）');
    } finally {
      // 无论成败都复位守卫，允许下次重试；不影响已 spawn 的 isolate。
      _startingIsolate = false;
    }
  }

  /// 清理 isolate（原 `_cleanupIsolate`）：终止 isolate + 关闭 ReceivePort + 关闭事件流。
  ///
  /// 统一处理：dispose 路径调用。先发 DisconnectCommand（由 facade 在调用前发出），
  /// 这里负责断开并释放本地句柄。
  Future<void> stop() async {
    _disposed = true;
    _isolateSendPort = null;
    _isolateReceivePort?.close();
    _isolateReceivePort = null;
    // beforeNextEvent 而非 immediate：让 isolate 有机会处理刚发的 DisconnectCommand，
    // 设置 _disposed=true 阻止残留回调继续 send 到已关闭的 ReceivePort。
    _isolateHandle?.kill(priority: Isolate.beforeNextEvent);
    _isolateHandle = null;
    await _eventsController.close();
  }
}
