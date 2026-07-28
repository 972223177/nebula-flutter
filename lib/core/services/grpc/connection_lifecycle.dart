/// 连接生命周期状态机（承载连接 phase 转移，无副作用）。
///
/// 拆分自原 [GrpcConnection] 持有的 `_lifecycle`（`LifecyclePhase`）字段，
/// 将该字段的状态转移逻辑下沉到本独立子组件，便于纯单测验证：
/// - [initial]：从未建立过连接
/// - [connected]：当前 channel 已 up
/// - [dropped]：曾连上后掉线
enum LifecyclePhase {
  initial,
  connected,
  dropped,
}

/// 连接生命周期状态机（纯状态转移，无副作用）。
///
/// 从 [GrpcConnection] 抽出的独立子组件：仅负责 [LifecyclePhase] 的状态转移，
/// 不涉及事件广播 / 重连策略。副作用（广播 onConnectionStateChanged、
/// 派发 ReconnectSuccessEvent、启动宽限期）由 facade 在调用这些方法后编排，
/// 因此本类可被单测纯验证转移，无需 mock 任何流。
class ConnectionLifecycle {
  LifecyclePhase _phase = LifecyclePhase.initial;

  LifecyclePhase get phase => _phase;

  bool get isConnected => _phase == LifecyclePhase.connected;

  /// 标记已连接，返回是否「重连恢复」（曾 connected 后 dropped 再 connected）。
  ///
  /// 与拆分前 `_markConnected` 的 `wasRecovery` 派生一致：仅当此前处于
  /// [LifecyclePhase.dropped] 才视为恢复，触发离线补偿。
  bool markConnected() {
    final isRecovery = _phase == LifecyclePhase.dropped;
    _phase = LifecyclePhase.connected;
    return isRecovery;
  }

  /// 标记断开（connected → dropped）。仅在已连接态有效；
  /// [LifecyclePhase.initial] / [LifecyclePhase.dropped] 下的掉线忽略，避免重复转移。
  void markDisconnected() {
    if (_phase == LifecyclePhase.connected) {
      _phase = LifecyclePhase.dropped;
    }
  }

  /// 硬重置：复位到初始态（登出 / 切换 host）。
  void resetToInitial() {
    _phase = LifecyclePhase.initial;
  }
}
