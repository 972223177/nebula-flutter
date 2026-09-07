import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/high_refresh_rate.dart';

void main() {
  group('enableHighRefreshRate (真机 120Hz 只跑 60Hz 兜底)', () {
    test('Android 平台应请求最高刷新率恰好一次', () async {
      var calls = 0;
      await enableHighRefreshRate(
        isAndroid: true,
        requestHighestRefreshRate: () async => calls++,
      );
      expect(calls, 1);
    });

    test('非 Android 平台不应发起请求(iOS/桌面走系统策略)', () async {
      var calls = 0;
      await enableHighRefreshRate(
        isAndroid: false,
        requestHighestRefreshRate: () async => calls++,
      );
      expect(calls, 0);
    });

    test('请求抛异常应被吞掉(失败安全,不阻断启动)', () async {
      var calls = 0;
      await enableHighRefreshRate(
        isAndroid: true,
        requestHighestRefreshRate: () async {
          calls++;
          throw Exception('模拟模式请求被 ROM 拒绝');
        },
      );
      // 不向上抛出即通过(未 await 到异常)
      expect(calls, 1, reason: '异常前请求已发出, swallowed 后流程继续');
    });
  });
}
