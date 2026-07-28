/// 连接层策略常量集中管理（应用级，全 App 统一）。
///
/// 将原先散落在 [ReconnectStrategy] / [HeartbeatService] / [GrpcCaller] /
/// [PendingPool] 及 feature 断连补偿步骤中的魔法常量收口到此处，便于统一审视
/// 与单测锁定契约；运行时行为完全不变。
///
/// 与 [GrpcTransportConfig] 的分工：
/// - [GrpcTransportConfig]：HTTP/2 传输层常量（keep-alive / 凭据 / 协议版本）。
/// - [ConnectionConfig]：连接策略常量（退避 / 熔断 / 心跳 / 缓冲 / 补偿步骤）。
///
/// 字段均为 `static const`，可直接用作构造器默认参数（Dart 默认参数须为常量）。
class ConnectionConfig {
  ConnectionConfig._();

  // ── 重连 / 退避 / 熔断 (ReconnectStrategy) ──

  /// 宽限期：连接断开后多久仍未连上才允许进入自动重连调度。
  static const Duration graceDuration = Duration(seconds: 5);

  /// 每小时最多重连次数（限流），超过即熔断。
  static const int maxRetriesPerHour = 10;

  /// 连续失败达到此次数即判 fatal，停止自动重连。
  static const int fatalThreshold = 10;

  /// 退避 base 延迟下限（秒），实际 = `1 << retryCount` clamp 到此区间。
  static const int backoffMinSeconds = 1;

  /// 退避 base 延迟上限（秒）。
  static const int backoffMaxSeconds = 30;

  // ── 通道清理 (GrpcIsolate._cleanupConnection) ──

  /// ClientChannel 关闭超时上限。
  ///
  /// 进入后台后底层 socket 失效，grpc-dart 的优雅 shutdown 在死网络上会长时间
  /// 挂起；一旦卡住，[_HandshakeState] 永久停在 probing，屏蔽后续所有重连
  /// （重连死锁，见 grpc_connection_review.md）。此处强制在 2s 内推进，旧
  /// channel 由 GC 回收，避免 _connect 卡在 cleanup 导致连不上。
  static const Duration channelShutdownTimeout = Duration(seconds: 2);

  // ── 心跳 / PONG (HeartbeatService) ──

  /// 应用层心跳最小间隔。
  static const Duration heartbeatMin = Duration(seconds: 30);

  /// 应用层心跳最大间隔（弱网时）。
  static const Duration heartbeatMax = Duration(seconds: 60);

  /// PONG 超时阈值（与 D-16 一致）。
  static const Duration pongTimeout = Duration(seconds: 8);

  // ── 发送缓冲 (GrpcCaller) ──

  /// 发送缓冲最大条目数，超出按 [BufferOverflowStrategy] 处理。
  static const int maxBufferSize = 1000;

  /// 缓冲请求 TTL：超过未发送则 complete connectionReset。
  static const Duration bufferTtl = Duration(seconds: 60);

  // ── PendingPool 超时 (PendingPool) ──

  /// 单请求超时：注册后 30s 未响应则 complete requestTimeout。
  static const Duration requestTimeout = Duration(seconds: 30);

  /// 重连后晚到响应清理窗口。
  static const Duration lateResponseWindow = Duration(seconds: 30);

  // ── 断连补偿步骤 (feature 层共享，消除 group/chat 重复定义) ──

  /// 补偿步骤并发批大小（群成员 / 活跃会话）。
  static const int pullConcurrency = 5;

  /// 补偿步骤单请求超时。
  static const Duration stepTimeout = Duration(seconds: 15);
}
