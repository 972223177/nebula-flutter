import 'package:nebula_flutter/core/services/grpc/connection_health.dart';

/// 连接质量分级，供 UI 展示连接状态图标（绿/黄/红）。
///
/// 基于 [ConnectionHealth] 的 healthScore + consecutiveFailures 计算。
/// 与 [ConnectionHealth] 的 0-100 healthScore 不同，Quality 是面向用户的
/// 三档枚举，UI 无需理解 healthScore 数值含义。
enum ConnectionQuality {
  /// 连接良好：healthScore >= 80 且无连续失败。
  /// UI 展示绿色图标。
  good,

  /// 连接一般：healthScore 50~79，或有少量连续失败。
  /// UI 展示黄色图标。
  fair,

  /// 连接差：healthScore < 50，或连续失败较多。
  /// UI 展示红色图标。
  poor,
}

/// 从 [ConnectionHealth] 计算连接质量分级。
///
/// 判断逻辑：
/// - good: healthScore >= 80 且 consecutiveFailures == 0
/// - fair: healthScore >= 50
/// - poor: 其余
ConnectionQuality qualityFromHealth(ConnectionHealth health) {
  if (health.healthScore >= 80 && health.consecutiveFailures == 0) {
    return ConnectionQuality.good;
  }
  if (health.healthScore >= 50) {
    return ConnectionQuality.fair;
  }
  return ConnectionQuality.poor;
}
