import 'package:flutter/services.dart';

import '../../../utils/nebula_logger.dart';
import '../platform_capability_interface.dart';

/// Android 平台能力采集（Dart 客户端侧）。
///
/// 通过 MethodChannel 调用 MainActivity 注册的 Kotlin 宿主方法，
/// 取回 GPU 后端（Vulkan）与内存事实。任何 [PlatformException] 均 [rethrow]，
/// 不做静默降级（AI-SPEC D2）。MethodChannel name 与 iOS 保持一致。
class AndroidPlatformCapability implements PlatformCapability {
  static const _channel = MethodChannel('com.nebula.flutter/platform_capability');

  static final _log = NebulaLogger('PlatformCapabilityAndroid');

  @override
  Future<CapabilityFacts> detect() async {
    _log.info('Android 平台能力检测开始');
    try {
      final result =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('getCapabilityFacts');
      if (result == null) {
        _log.warning('Android 平台能力返回为 null');
        throw PlatformException(
          code: 'null_result',
          message: 'Android 平台能力返回为 null',
        );
      }
      return CapabilityFacts.fromMap(result);
    } on PlatformException {
      // 不静默降级：透传给上层，由 Detector 转为 LlmUnsupported。
      rethrow;
    }
  }

  @override
  Future<int> getFreeDiskBytes(String path) async {
    final result = await _channel.invokeMethod<int>(
      'getFreeDiskBytes',
      {'path': path},
    );
    // 原生返回 null（异常/不支持）时保守返回 0，调用方按「空间不足」兜底。
    return result ?? 0;
  }

  @override
  Future<int> getAvailableMemoryBytes() async {
    // 移动端 detect 返回的 availableMemoryBytes 已是 availMem（可用语义，非总内存），
    // 与桌面端区分：本方法返回真实可用内存。
    return (await detect()).availableMemoryBytes;
  }
}
