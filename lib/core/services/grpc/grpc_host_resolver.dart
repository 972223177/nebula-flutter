import 'dart:io' show Platform;

/// 平台自适应的后端地址解析器。

class GrpcHostResolver {
  static const int _defaultPort = 9090;
  String? _customHost;

  /// 设置自定义 host，覆盖平台默认值
  void setCustomHost(String host) {
    _customHost = host;
  }

  /// 解析并返回完整后端地址
  String resolve() {
    if (_customHost != null) {
      return 'http://$_customHost:$_defaultPort';
    }

    // Android 模拟器使用 10.0.2.2 访问宿主机
    if (Platform.isAndroid) {
      return 'http://10.0.2.2:$_defaultPort';
    }

    // iOS 模拟器 / macOS / Linux / Windows
    return 'http://localhost:$_defaultPort';
  }
}
