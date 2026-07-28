import 'package:flutter/foundation.dart';
import 'package:grpc/grpc.dart';

/// gRPC 传输层配置（应用级常量集中管理）。
///
/// 这些参数与具体连接（host / port / token）无关，全 App 统一，原先散落在
/// [GrpcIsolate] 的 `_protocolVersion` / `_handshakeTimeout` / `_createChannel`
/// 内联 [ChannelOptions] 中。集中后便于统一审视、单测锁定契约，且不影响任何
/// 运行时行为。
///
/// ## keep-alive 契约
/// [keepAlivePingInterval] 固定 30s（原随机区间已改为固定，见提交历史）；它与
/// [ConnectionHealthMonitor] 的业务心跳（30~60s）相互独立：前者是 HTTP/2 传输层
/// 保活探测，后者是应用层可达性探测（PING/PONG 计算延迟）。
class GrpcTransportConfig {
  GrpcTransportConfig._();

  /// Envelope 协议版本号（见 `Envelope.protocolVersion`）。
  static const int protocolVersion = 1;

  /// HTTP/2 握手 + PING/PONG 探测超时：超时即判定连接不可用，触发重连。
  static const Duration handshakeTimeout = Duration(seconds: 5);

  /// HTTP/2 keep-alive 发送间隔（固定 30s，无 jitter）。
  static const Duration keepAlivePingInterval = Duration(seconds: 30);

  /// HTTP/2 keep-alive 等待 PONG 的超时。
  static const Duration keepAliveTimeout = Duration(seconds: 10);

  /// 无业务调用时也持续保活探测。
  static const bool permitKeepAliveWithoutCalls = true;

  /// 构造 [ClientChannel] 所需的 [ChannelOptions]。
  ///
  /// 凭据按 [kReleaseMode] 区分：release 走 TLS，debug 走明文（本地开发用）。
  static const ChannelOptions channelOptions = ChannelOptions(
    credentials: kReleaseMode
        ? ChannelCredentials.secure()
        : ChannelCredentials.insecure(),
    keepAlive: ClientKeepAliveOptions(
      pingInterval: keepAlivePingInterval,
      timeout: keepAliveTimeout,
      permitWithoutCalls: permitKeepAliveWithoutCalls,
    ),
  );
}
