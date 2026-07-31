import 'package:nebula_flutter/core/services/grpc/grpc_host_resolver.dart';

/// 连接目标（host/port）配置与默认解析。
///
/// 从 [GrpcConnection] 抽出的纯配置子组件：持有当前 host/port，
/// 负责通过 [GrpcHostResolver] 解析默认地址。重连 / 切换 host 的副作用
/// （[forceReconnect]）仍由 facade 编排，本类不感知 isolate / 状态机。
class ConnectionTarget {
  String? _host;
  int _port = 9090;
  final GrpcHostResolver _resolver;

  ConnectionTarget({GrpcHostResolver? resolver})
      : _resolver = resolver ?? GrpcHostResolver();

  String? get host => _host;
  int get port => _port;

  GrpcHostResolver get defaultHostResolver => _resolver;

  void configure({required String host, int port = 9090}) {
    _host = host;
    _port = port;
  }

  /// 使用 [GrpcHostResolver] 解析 host 并写入配置。
  ///
  /// 若 host 已存在（非空且非空串），跳过解析避免覆盖显式配置。
  void initHostByDefault() {
    if (_host != null && _host!.isNotEmpty) return;
    final addr = _resolver.resolve();
    final colon = addr.lastIndexOf(':');
    final host = colon > 0 ? addr.substring(0, colon) : addr;
    final port = colon > 0
        ? int.tryParse(addr.substring(colon + 1)) ?? 9090
        : 9090;
    configure(host: host, port: port);
  }
}
