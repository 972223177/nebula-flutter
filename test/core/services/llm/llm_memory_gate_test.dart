import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';

/// RAM 门控原语测试（P0-4 底层逻辑）。
///
/// 公式口径须与 [ModelManager.load] 完全一致，避免加载门控与下载门控漂移。
void main() {
  group('requiredMemoryBytes', () {
    test('返回 模型体积 * 1.3 + 200MB 安全余量', () {
      const size = 100 * 1024 * 1024; // 100MB
      final required = requiredMemoryBytes(size);
      final expected = (size * 1.3).toInt() + 200 * 1024 * 1024;
      expect(required, expected);
    });
  });

  group('canLoadModel', () {
    test('可用内存 >= 所需时返回 true', () {
      const size = 100 * 1024 * 1024;
      final required = requiredMemoryBytes(size);
      expect(
        canLoadModel(availableRamBytes: required, modelFileSizeBytes: size),
        isTrue,
      );
      expect(
        canLoadModel(availableRamBytes: required + 1, modelFileSizeBytes: size),
        isTrue,
      );
    });

    test('可用内存不足时返回 false', () {
      const size = 100 * 1024 * 1024;
      final required = requiredMemoryBytes(size);
      expect(
        canLoadModel(availableRamBytes: required - 1, modelFileSizeBytes: size),
        isFalse,
      );
      expect(
        canLoadModel(availableRamBytes: 0, modelFileSizeBytes: size),
        isFalse,
      );
    });
  });
}
