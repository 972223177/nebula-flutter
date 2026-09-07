import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/ai/data/repositories/sensitive_word_repository_provider.dart';
import 'package:nebula_flutter/features/ai/providers/output_filter_provider.dart';

/// 敏感词词库同步 Notifier（SVC-03 配套）。
///
/// 职责（单一）：
/// 1. 登录态达成后主动调用 [SensitiveWordRepository.downloadAll] 拉取全量词库，
///    注入 [OutputFilter.setWords] 重建 AC 自动机。
/// 2. 监听 `SENSITIVE_WORD_UPDATED` 推送，收到后重新拉取（热更新）。
/// 3. 登出时清空词库，使 [OutputFilter] 退化为「不过滤」默认态。
///
/// 不持有词库快照本身（快照在 [OutputFilter]）；本类只负责"何时拉取 + 推给谁"。
/// 拉取失败不静默忽略但也不崩溃：记录 warning 日志，[OutputFilter] 维持当前（或空）
/// 词库，保证过滤服务始终可用、下次登录/推送再重试。
final sensitiveWordNotifierProvider =
    NotifierProvider<SensitiveWordNotifier, void>(SensitiveWordNotifier.new);

class SensitiveWordNotifier extends Notifier<void> {
  static final _log = const NebulaLogger('SensitiveWordNotifier');

  @override
  void build() {
    // 普通 NotifierProvider 默认即 keepAlive，故本 Notifier 跨登录态长期存活、
    // 订阅随容器销毁而取消；无需显式 ref.keepAlive()（R3 中为 no-op）。

    // 业务级 push：Notifier 内部订阅，生命周期对齐（与 conversation_list 等一致）。
    final pushSub = ref
        .read(pushEventDispatcherProvider)
        .onSensitiveWordUpdated
        .listen((payload) {
      _log.info(
        '收到 SENSITIVE_WORD_UPDATED(version=${payload.version})，重新拉取词库',
      );
      unawaited(_triggerLoad());
    });
    ref.onDispose(pushSub.cancel);

    // 登录态变化 → 登录后拉取，登出后清空。
    ref.listen<AuthState>(authNotifierProvider, (_, next) {
      if (next is AuthAuthenticated) {
        unawaited(_triggerLoad());
      } else if (next is AuthUnauthenticated) {
        ref.read(outputFilterProvider).setWords(const []);
        _log.info('已登出，敏感词词库清空（退化为不过滤）');
      }
    });

    // 若启动时已处于登录态（缓存 token 有效），主动拉取一次。
    if (ref.read(authNotifierProvider) is AuthAuthenticated) {
      unawaited(_triggerLoad());
    }
  }

  /// 拉取词库并注入 [OutputFilter]。
  ///
  /// 失败仅记录 warning（不向上抛、不静默吞），[OutputFilter] 维持现状，
  /// 保证过滤服务始终可用。构建走 [OutputFilter.setWordsInBackground]（后台
  /// isolate）：数千条词表的 AC 构建不再阻塞主 isolate 的会话列表首帧窗口。
  Future<void> _triggerLoad() async {
    try {
      final repo = ref.read(sensitiveWordRepositoryProvider);
      final words = await repo.downloadAll();
      await ref.read(outputFilterProvider).setWordsInBackground(words);
      _log.info('敏感词词库已加载：${words.length} 条');
    } catch (e) {
      _log.warning('敏感词词库拉取失败（维持当前词库，下次登录/推送重试）: $e');
    }
  }

  /// 管理员触发词库重载（调 `admin/sensitive_word_reload`），成功后由服务端 PUSH 热更新。
  ///
  /// 透传异常供调用方（管理界面）捕获展示。
  Future<void> reload() => ref.read(sensitiveWordRepositoryProvider).reload();
}
