import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show assistantSessionRepoProvider;
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

/// AI 助手入口的交互状态（ViewModel 层，与 UI 解耦）。
///
/// [AiAssistantEntryReady] 为常态（含 [preparing] 等待态）；
/// [AiAssistantEntryNavigate] 为一次性的导航意图，由 UI 经 [ref.listen] 消费后跳转，
/// 不在 ViewModel 内直接操作路由。
sealed class AiAssistantEntryState {
  const AiAssistantEntryState();
}

/// 常态：入口可点击。[preparing]=true 表示正在异步准备（目录扫描中）。
final class AiAssistantEntryReady extends AiAssistantEntryState {
  final bool preparing;

  const AiAssistantEntryReady({this.preparing = false});
}

/// 一次性导航意图：UI 监听后跳转到 [route]（AI 助手对话 / 模型设置页）。
final class AiAssistantEntryNavigate extends AiAssistantEntryState {
  final String route;

  const AiAssistantEntryNavigate(this.route);
}

/// AI 助手入口 ViewModel。
///
/// 封装「点击入口」的业务逻辑：先确保已下载模型列表为最新（异步扫描目录），
/// 再依据 [aiChatAvailableProvider] 决定目标路由，发出一次性 [AiAssistantEntryNavigate]。
/// UI 只负责展示 [preparing] 与消费导航意图，不承载任何业务判断。
class AiAssistantEntryNotifier extends Notifier<AiAssistantEntryState> {
  @override
  AiAssistantEntryState build() => const AiAssistantEntryReady();

  /// 打开 AI 助手入口：准备（刷新模型列表）→ 判定可用性 → 发出导航意图。
  ///
  /// 幂等：准备中再次调用直接忽略，避免重复导航。
  Future<void> open() async {
    // 防重入：准备中忽略后续点击。
    if (state case AiAssistantEntryReady(:final preparing) when preparing) return;

    state = const AiAssistantEntryReady(preparing: true);
    try {
      // 确保已下载模型列表为最新（一次性异步扫描目录）。
      await ref.read(modelProviderProvider.notifier).refreshDownloadedIds();
      final available = ref.read(aiChatAvailableProvider);
      state = AiAssistantEntryNavigate(
        available ? RoutePaths.aiAssistant : RoutePaths.modelSetup,
      );
    } on Object {
      // 任何异常都回退到可点击态，交予用户重试，避免进度环卡死。
      state = const AiAssistantEntryReady();
    }
  }
}

/// AI 助手入口 ViewModel Provider。
final aiAssistantEntryProvider =
    NotifierProvider<AiAssistantEntryNotifier, AiAssistantEntryState>(
  AiAssistantEntryNotifier.new,
);

/// AI 助手条目的最近消息预览（subtitle 消息概要位）。
///
/// 取默认会话（personaId=''）最后一条消息内容；无消息时为 null →
/// 调用方显示引导文案。数据源为本地 Drift（DB 即 SSOT），消息变化自动推送，
/// 与普通会话 tile 的 `lastMessagePreview` 语义一致。
final aiAssistantEntryPreviewProvider =
    StreamProvider.autoDispose<String?>((ref) async* {
  final repo = ref.watch(assistantSessionRepoProvider);
  final sessionId = await repo.ensureDefaultSession();
  if (sessionId.isEmpty) {
    yield null;
    return;
  }
  yield* repo.watchMessages(sessionId).map(
        (msgs) => msgs.isEmpty ? null : msgs.last.content,
      );
});
