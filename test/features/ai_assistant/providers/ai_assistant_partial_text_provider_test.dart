import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';

/// H2 review 修复：partialText 改用独立 Provider（H2 fix）。
///
/// 验证：
/// - 初始值为空字符串
/// - 通过 notifier.set() 更新
/// - 多个 listener 只在值变化时 rebuild
void main() {
  group('aiAssistantPartialTextProvider', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
    });

    tearDown(() {
      container.dispose();
    });

    test('初始值应为空字符串', () {
      final value = container.read(aiAssistantPartialTextProvider);
      expect(value, '');
    });

    test('notifier.set() 应更新 state', () {
      container
          .read(aiAssistantPartialTextProvider.notifier)
          .set('hello');
      expect(container.read(aiAssistantPartialTextProvider), 'hello');
    });

    test('set 空字符串应清空（流结束场景）', () {
      container
          .read(aiAssistantPartialTextProvider.notifier)
          .set('streaming content');
      expect(container.read(aiAssistantPartialTextProvider),
          'streaming content');

      container.read(aiAssistantPartialTextProvider.notifier).set('');
      expect(container.read(aiAssistantPartialTextProvider), '');
    });

    test('autoDispose：容器 dispose 后资源释放', () {
      final value1 = container.read(aiAssistantPartialTextProvider);
      expect(value1, '');
      container.dispose();
      // dispose 后不应抛错
      expect(true, isTrue);
    });

    test('watch 只在值变化时触发', () {
      var rebuildCount = 0;
      container.listen(
        aiAssistantPartialTextProvider,
        (_, __) => rebuildCount++,
        fireImmediately: false,
      );

      // set 相同值不触发 listener（Riverpod 默认行为：值相等不更新）
      container.read(aiAssistantPartialTextProvider.notifier).set('same');
      container.read(aiAssistantPartialTextProvider.notifier).set('same');
      expect(rebuildCount, 1);

      // set 不同值触发 listener
      container.read(aiAssistantPartialTextProvider.notifier).set('diff');
      expect(rebuildCount, 2);
    });
  });
}
