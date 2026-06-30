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
  /// 仅移动端且真机或检测失败、且未通过 SP/code 配置 IP 时返回 `true`。
  /// 桌面端不进入设备检测，isPhysicalDevice 保持 null，本方法返回 false。
  bool get needsManualConfig =>
      isPhysicalDevice != false && _customHost == null;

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
