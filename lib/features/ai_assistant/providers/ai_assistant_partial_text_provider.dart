import 'package:flutter_riverpod/flutter_riverpod.dart';

/// AI 助手流式生成的 partial text（独立 Provider，避免整个 Notifier state 变更触发 ListView 重建）。
///
/// ## 问题（H2 review）
///
/// 旧实现里 `AiGenerating.partialText` 字段随每个 chunk 更新 →
/// `state = AiGenerating(...)` 触发整个 ref.watch 链重建 →
/// ListView.builder 重新评估所有 itemBuilder。
///
/// 流式生成期间 100+ 个 chunk 触发 100+ 次完整 rebuild，
/// 字符越多 rebuild 越慢（partialText 越长，AiMessageBubble 的 MarkdownBody
/// 解析代价越高）。
///
/// ## 解决
///
/// 把 partialText 移出 [AiChatState]，改由独立 Provider 持有：
///
/// - Notifier: 流式 chunk 仅写 `ref.read(aiAssistantPartialTextProvider.notifier).set(...)`
/// - UI: [StreamingMessageBubble] 用 `ConsumerWidget` 仅 watch 此 provider
/// - ListView itemBuilder: state 变化触发 rebuild，但只有依赖 partialText 的
///   widget（最后一个 item 的 StreamingMessageBubble）会 rebuild
/// - State 切换（生成中 / 完成）需 rebuild：用户视角下这是罕见事件
///
/// ## autoDispose
///
/// 流式生成是 ephemeral state：离开页面（autoDispose 触发 Notifier）时
/// 无需保留。autoDispose 确保资源立即释放。
class _PartialTextNotifier extends Notifier<String> {
  @override
  String build() => '';

  /// 写入新 partial text。仅供 Notifier 内部调用。
  void set(String value) => state = value;
}

final aiAssistantPartialTextProvider =
    NotifierProvider.autoDispose<_PartialTextNotifier, String>(
  _PartialTextNotifier.new,
);
