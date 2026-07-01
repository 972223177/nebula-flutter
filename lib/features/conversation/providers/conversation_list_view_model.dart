import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/cancel_scope.dart';
import '../data/models/conversation_model.dart';
import 'conversation_list_provider.dart';

// ==========================================================================
// 会话列表页状态
// ==========================================================================

sealed class ConversationListPageState {
  const ConversationListPageState();
}

class ConversationListPageLoading extends ConversationListPageState {
  const ConversationListPageLoading();
}

class ConversationListPageError extends ConversationListPageState {
  final String message;
  const ConversationListPageError(this.message);
}

class ConversationListPageReady extends ConversationListPageState {
  final List<ConversationModel> conversations;
  const ConversationListPageReady({required this.conversations});
}

// ==========================================================================
// ConversationListPageNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 内部 watch conversationListProvider（全局）→ 映射为页面 state。
// Widget 只接触 ViewModel，不直接 watch 全局。
class ConversationListPageNotifier
    extends Notifier<ConversationListPageState> with CancelScope<ConversationListPageState> {
  @override
  ConversationListPageState scopedBuild() {
    final convList = ref.watch(conversationListProvider);

    if (convList is ConvListLoaded) {
      return ConversationListPageReady(conversations: convList.conversations);
    }
    if (convList is ConvListError) return ConversationListPageError(convList.message);
    return const ConversationListPageLoading();
  }

  /// 重试/刷新加载（委派给全局 Notifier）。
  /// 返回 `true` 表示成功，`false` 表示失败。
  Future<bool> refresh() async {
    return ref.read(conversationListProvider.notifier).refresh();
  }

  /// 删除会话（仅删除记录）。
  Future<void> deleteConversation(String conversationId) async {
    await ref
        .read(conversationListProvider.notifier)
        .deleteConversation(conversationId);
  }
}

final conversationListPageViewModelProvider =
    NotifierProvider.autoDispose<ConversationListPageNotifier,
        ConversationListPageState>(ConversationListPageNotifier.new);
