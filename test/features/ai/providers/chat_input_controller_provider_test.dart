import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';

void main() {
  /// P0-2 验收：不同会话的输入框控制器互相隔离。
  test('不同 conversationId 的草稿互不串号', () {
    final container = ProviderContainer();

    final a = container.read(chatInputControllerProvider('convA'));
    final b = container.read(chatInputControllerProvider('convB'));

    // 会话 A 输入未发草稿。
    a.text = '会话 A 的草稿';
    expect(a.text, '会话 A 的草稿');
    expect(b.text, isEmpty, reason: '会话 B 不应被 A 的草稿污染');

    container.dispose();
  });

  /// 退出会话（监听移除）后草稿清空，再次进入为全新空控制器，不积压内存。
  test('退出会话后草稿清空，再次进入不保留', () async {
    final container = ProviderContainer();

    // 进入会话 A（listen 模拟 ChatPage 的 ref.watch 保活）。
    final sub = container.listen(
      chatInputControllerProvider('convA'),
      (previous, next) {},
    );
    final ctrl = sub.read();
    ctrl.text = '会话 A 的未发草稿';
    expect(ctrl.text, '会话 A 的未发草稿');

    // 退出会话：取消监听 → autoDispose 释放控制器（延迟到事件循环）。
    sub.close();
    await Future<void>.delayed(Duration.zero);

    // 再次进入：应为全新实例，草稿已清空。
    final reEnter = container.read(chatInputControllerProvider('convA'));
    expect(reEnter, isNot(same(ctrl)), reason: '退出后应为新实例');
    expect(reEnter.text, isEmpty, reason: '退出后再进入不应保留上次草稿');

    container.dispose();
  });
}
