/// 断连补偿流程的状态快照。
///
/// 记录本次补偿的开始时间与每步的失败信息（key 为步骤名）。
/// [errors] 非空不代表补偿失败，只是部分步骤需要下次重连后再次补偿。
class CompensateState {
  /// 补偿流程开始时间。
  final DateTime startedAt;

  /// 步骤 key → 错误对象。
  ///
  /// 步骤 key 格式约定：
  /// - `conversation/list`：会话列表拉取失败
  /// - `message/{conversationId}`：某会话的 seq 查询或消息补拉失败
  /// - `friend/requests` / `friend/list`：好友相关步骤失败
  /// - `group/{conversationId}/members`：某群成员拉取失败
  final Map<String, Object> errors;

  const CompensateState({required this.startedAt, this.errors = const {}});

  /// 复制并替换 [errors]。
  CompensateState copyWith({Map<String, Object>? errors}) =>
      CompensateState(startedAt: startedAt, errors: errors ?? this.errors);

  /// 是否存在任何步骤失败。
  bool get hasErrors => errors.isNotEmpty;
}
