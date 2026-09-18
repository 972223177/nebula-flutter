import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode;

/// 平台自适应的后端地址解析器。
///
/// 回落优先级：custom host（SP / 设置页）→ 打包构建（非 debug）内置默认
/// → 真机内置默认 → Android 模拟器 10.0.2.2 → localhost。
class GrpcHostResolver {
  static const int _defaultPort = 9090;

  /// SharedPreferences 中开发机 IP 的 key。
  static const String spKeyDevHost = 'grpc_dev_host';

  /// 内置默认服务器地址（免手工配置开发机 IP）。
  ///
  /// 打包构建（profile/release，任意平台）与移动端真机在未配置 custom host
  /// 时使用本地址——原行为回落 `localhost` 在真机/装机后必然连不上。
  /// debug + 桌面/模拟器仍保留本地开发回落（localhost / 10.0.2.2）。
  ///
  /// 打不同环境的包可覆盖：
  /// `flutter build apk --profile --dart-define=NEBULA_GRPC_HOST=1.2.3.4`
  static const String builtinDefaultHost = String.fromEnvironment(
    'NEBULA_GRPC_HOST',
    defaultValue: '116.196.96.146',
  );

  /// [isDebugMode] 为常量 [kDebugMode]，测试可注入以覆盖打包路径分支。
  GrpcHostResolver({bool? isDebugMode})
      : _isDebugMode = isDebugMode ?? kDebugMode;

  final bool _isDebugMode;

  String? _customHost;

  /// 是否为移动平台（Android/iOS）。
  /// 由 [_detectDevice] 设置，桌面端保持 false。
  bool _isMobile = false;

  /// 是否为物理设备。
  ///
  /// - `true`：真机
  /// - `false`：模拟器
  /// - `null`：未检测（桌面端或检测超时）
  bool? isPhysicalDevice;

  /// 是否需要用户手动配置开发机 IP。
  ///
  /// 仅移动端且真机/检测超时、且未通过 SP/code 配置 IP 时返回 `true`。
  /// 桌面端 _isMobile=false，直接跳过。
  ///
  /// **注意**：未配置时 [resolve] 会回落 [builtinDefaultHost]（内置默认
  /// 服务器，见类顶部说明），连接可用不依赖本标志——本标志仅表示"用户尚未
  /// 自定义地址"，不再作为"必须手工配置"的门禁。
  bool get needsManualConfig =>
      _isMobile && isPhysicalDevice != false && _customHost == null;

  /// 设置自定义 host，覆盖平台默认值。
  void setCustomHost(String host) {
    _customHost = host;
  }

  /// 标记为移动平台，供 [_detectDevice] 在检测入口调用。
  /// 桌面端不调用本方法，_isMobile 保持 false。
  void markAsMobile() {
    _isMobile = true;
  }

  /// 解析并返回 host:port（不含 URI scheme）。
  ///
  /// gRPC ClientChannel 只用 hostname + port，不读 scheme；
  /// scheme 前缀反而可能在未来 gRPC 版本变更时引发兼容问题。
  String resolve() {
    if (_customHost != null) {
      // _customHost 可能已含端口（如 SP 恢复的 "192.168.1.1:9090"），不再追加
      if (_customHost!.contains(':')) return _customHost!;
      return '$_customHost:$_defaultPort';
    }
    // 打包构建（profile/release）→ 一律内置默认服务器（含 macOS 桌面包，
    // 避免装机后回落 localhost 连不上）。
    if (!_isDebugMode) {
      return '$builtinDefaultHost:$_defaultPort';
    }
    // 真机（含检测超时，isPhysicalDevice == null）→ 内置默认服务器，
    // 免去在真机上手工输入开发机 IP。
    if (_isMobile && isPhysicalDevice != false) {
      return '$builtinDefaultHost:$_defaultPort';
    }
    if (Platform.isAndroid && isPhysicalDevice == false) {
      return '10.0.2.2:$_defaultPort';
    }
    return 'localhost:$_defaultPort';
  }
}
