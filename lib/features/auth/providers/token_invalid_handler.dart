import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/nebula_logger.dart';
import '../../chat/providers/connection_provider.dart';
import 'auth_provider.dart';

/// 全局 Token 失效处理器。
///
/// 职责：统一响应任何来源的 1101/1102/1103（Token 无效/过期/设备不匹配），
/// 执行一次 tokenReconnect 后再决定是否判定为不可恢复。
///
/// ## 竞态保护
/// [_isProcessing] 守卫确保同一时间只有一个 token 失效流程在执行。
/// 并发 1101 请求（如页面同时发出多个 API 调用全部返回 1101）仅触发一次处理。
///
/// ## 使用
/// ```dart
/// ref.read(tokenInvalidHandlerProvider.notifier).handleTokenInvalid();
/// ```
class TokenInvalidHandler extends Notifier<void> {
  static final _log = NebulaLogger('TokenInvalidHandler');

  /// 守卫：防止并发处理。收到 1101 时置 true，处理完重置。
  bool _isProcessing = false;

  @override
  void build() {} // 无状态

  /// 处理 Token 失效：尝试 tokenReconnect，失败则登出。
  ///
  /// 调用方无需关心结果——处理完成后 AuthState 会变更，GoRouter redirect
  /// 自动驱动页面跳转（成功 → 首页，失败 → 登录页）。
  Future<void> handleTokenInvalid() async {
    if (_isProcessing) {
      _log.info('已有 token 失效处理进行中，跳过本次');
      return;
    }
    _isProcessing = true;
    try {
      final tokenManager = ref.read(tokenManagerProvider);
      final oldToken = tokenManager.getToken();
      if (oldToken == null || oldToken.isEmpty) {
        _log.info('无有效 token，直接登出');
        await _requestLogout();
        return;
      }

      _log.info('Token 失效 → 尝试 tokenReconnect...');
      final repo = ref.read(authRepositoryProvider);
      try {
        final newToken = await repo.tokenReconnect(oldToken);
        if (newToken.isNotEmpty) {
          // 刷新成功 → 写入引擎，保持登录态
          ref.read(grpcEngineProvider).updateToken(newToken);
          _log.info('Token 刷新成功，保持登录态');
          return;
        }
      } on Exception catch (e) {
        _log.warning('tokenReconnect 失败: $e');
      }

      // 刷新失败 → 登出
      await _requestLogout();
    } finally {
      _isProcessing = false;
    }
  }

  Future<void> _requestLogout() async {
    _log.info('Token 不可恢复 → 登出');
    await ref.read(authNotifierProvider.notifier).logout();
  }

  /// 便捷方法：在任意 Repository/Notifier 的 catch 中调用，自动路由 1101。
  ///
  /// 用法：
  /// ```dart
  /// } on UnauthorizedException {
  ///   TokenInvalidHandler.route(ref);
  /// }
  /// ```
  static void route(Ref ref) {
    ref.read(tokenInvalidHandlerProvider.notifier).handleTokenInvalid();
  }
}

final tokenInvalidHandlerProvider =
    NotifierProvider<TokenInvalidHandler, void>(TokenInvalidHandler.new);
