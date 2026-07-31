import 'package:flutter/services.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';

/// Android 平台能力采集（Dart 客户端侧）。
///
/// 通过 MethodChannel 调用 MainActivity 注册的 Kotlin 宿主方法，
/// 取回 GPU 后端（Vulkan）与内存事实。任何 [PlatformException] 均 [rethrow]，
/// 不做静默降级（AI-SPEC D2）。MethodChannel name 与 iOS 保持一致。
class AndroidPlatformCapability implements PlatformCapability {
  static const _channel = MethodChannel('com.nebula.flutter/platform_capability');

  static final _log = const NebulaLogger('PlatformCapabilityAndroid');

  /// [detect] 结果缓存：设备级静态事实（GPU + 物理内存），仅采集一次。
  /// [getAvailableMemoryBytes] 复用本缓存，避免 OOM 2s 轮询反复触发全量检测。
  CapabilityFacts? _cachedFacts;

  @override
  Future<CapabilityFacts> detect() async {
    if (_cachedFacts != null) return _cachedFacts!;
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
      final facts = CapabilityFacts.fromMap(result);
      _cachedFacts = facts;
      return facts;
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
    // 移动端原生 availableMemoryBytes 为静态常量（0.8×物理内存，与运行时无关），
    // 复用 [detect] 缓存，避免 OOM 监控每 2s 重跑 MethodChannel 全量检测并打印日志。
    final facts = _cachedFacts ??= await detect();
    return facts.availableMemoryBytes;
  }
}
