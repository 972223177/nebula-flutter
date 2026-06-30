import 'dart:io' show Platform;

import '../../utils/nebula_logger.dart';

/// 平台自适应的后端地址解析器。

class GrpcHostResolver {
  static final _log = NebulaLogger('GrpcHostResolver');
  static const int _defaultPort = 9090;
  String? _customHost;

  /// 设置自定义 host，覆盖平台默认值。
  void setCustomHost(String host) {
    _customHost = host;
  }

  /// 解析并返回完整后端地址。
  String resolve() {
    if (_customHost != null) {
      return 'http://$_customHost:$_defaultPort';
    }

    // Android 模拟器使用 10.0.2.2 访问宿主机
    if (Platform.isAndroid) {
      return 'http://10.0.2.2:$_defaultPort';
    }

    // iOS 模拟器 / macOS / Linux / Windows
    // 真机上 localhost 指向设备自身而非开发机，需通过 setCustomHost 指定
    if (!Platform.isAndroid && !_isSimulator()) {
      _log.warning(
        '解析到 localhost，真机可能无法连接后端。'
        '请通过 GrpcHostResolver.setCustomHost() 设置开发机 IP。',
      );
    }
    return 'http://localhost:$_defaultPort';
  }

  /// 简单模拟器检测（非 Android 平台）。
  bool _isSimulator() {
    try {
      return Platform.isMacOS || Platform.isWindows || Platform.isLinux;
    } catch (_) {
      return false;
    }
  }
}
