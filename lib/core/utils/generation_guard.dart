/// 单调代次守卫（stale-result guard）。
///
/// 解决的竞态：异步操作飞行期间，生命周期事件（登录/登出、Notifier build 重建、
/// 推送热更新）推进「当前代次」；旧操作携带的过期快照返回后**不得落地**，
/// 避免用过期结果覆盖新状态（auth flip-flop / 列表回退 / 旧词表覆盖新词表）。
///
/// 单调计数器天然表达「谁更晚发生谁优先」的时序语义，且无 boolean 守卫 flag
/// 的漂移 / 漏置风险——守卫判断集中在 [isStale] 一处，不散落各分支。
///
/// ## 与 CancellationToken 的分工（何时用哪个）
///
/// - [CancellationToken]（`core/services/grpc/cancel_token.dart`）是**协作式取消**：
///   能真正中断在途操作（`throwIfCanceled` 沿调用链传播异常）；
/// - 本工具是**结果侧丢弃**：不中断在途计算（isolate 构建 / 目录扫描 / 网络刷新
///   本身照常完成），仅在其返回时判定「结果已过期」而不落地。适用于无法中断
///   （外部 isolate 计算）、不值得中断（廉价只读扫描）或中断语义不存在的场景。
///
/// ## 用法
///
/// ```dart
/// final _guard = GenerationGuard();
///
/// Future<void> reload() async {
///   final gen = _guard.next();          // 发起前开启新代次并捕获
///   final data = await _compute();      // 在途计算
///   if (_guard.isStale(gen)) return;    // 每个 await 恢复后自检，过期丢弃
///   _apply(data);                       // 仅最新代次落地
/// }
///
/// Future<void> onLogout() {
///   _guard.invalidate();                // 生命周期事件：所有在途代次立即过期
/// }
/// ```
///
/// 项目内使用点：TokenService.refresh（auth 生命周期）、ModelProvider
/// （目录扫描回填）、OutputFilter.setWordsInBackground（AC 自动机后台构建）。
library;

/// 单调代次守卫——异步结果的时效性判定（详见库文档）。
class GenerationGuard {
  int _generation = 0;

  /// 开启新代次：递增计数并返回捕获值（异步操作发起前调用）。
  int next() => ++_generation;

  /// 使所有在途代次立即过期（登出 / 状态重置 / 被更新的生命周期事件取代），
  /// 返回新代次。等价于 [next]，语义上表达"作废"而非"发起新操作"。
  int invalidate() => ++_generation;

  /// [captured]（[next] / [invalidate] 返回的快照）是否已过期。
  ///
  /// 过期 = 之后发生过任何 [next] / [invalidate] 调用；过期结果应丢弃，不落地。
  bool isStale(int captured) => captured != _generation;
}
