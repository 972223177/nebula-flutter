import 'dart:io' show Platform;

/// 平台自适应的后端地址解析器。
class GrpcHostResolver {
  static const int _defaultPort = 9090;

  /// SharedPreferences 中开发机 IP 的 key。
  static const String spKeyDevHost = 'grpc_dev_host';

  String? _customHost;

  /// 是否为物理设备。
  ///
  /// - `true`：真机
  /// - `false`：模拟器
  /// - `null`：未检测
  bool? isPhysicalDevice;

  /// 是否需要用户手动配置开发机 IP。
  ///
  /// 仅移动端真机（或检测失败）且未配置时才返回 `true`。
  /// 桌面平台使用 `localhost` 即可访问，不触发配置。
  bool get needsManualConfig {
    if (_customHost != null) return false;
    // 非移动端：Desktop 用 localhost，Web 也用 localhost
    if (!(Platform.isAndroid || Platform.isIOS)) return false;
    // 移动端：已知模拟器 → 默认地址可用
    if (isPhysicalDevice == false) return false;
    // 移动端：真机或检测失败 → 需要配置
    return true;
  }

  /// 设置自定义 host，覆盖平台默认值。
  void setCustomHost(String host) {
    _customHost = host;
  }

  /// 解析并返回完整后端地址。
  String resolve() {
    if (_customHost != null) {
      return 'http://$_customHost:$_defaultPort';
    }
    if (Platform.isAndroid) {
      return 'http://10.0.2.2:$_defaultPort';
    }
    return 'http://localhost:$_defaultPort';
  }
}
