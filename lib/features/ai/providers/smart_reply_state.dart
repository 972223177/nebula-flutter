import '../data/smart_reply_service.dart';

/// 智能回复状态机的唯一状态源（sealed 五态）。
///
/// 五态均携带 [mode] 与 [polishStyle]，UI 的 SegmentedButton / ChoiceChip
/// 选中态直接从 state 派生（不依赖 Notifier 私有字段），字段变更必须 emit 新
/// state 才能驱动 rebuild（[评审回填 HIGH-1]）。
///
/// b7 诚实终态：移除 `SmartReplyStreaming`，服务终态一次性产出，UI 仅呈现
/// Loading→Ready，不再用伪流式闪烁光标。
sealed class SmartReplyState {
  /// 当前回复模式（上下文回复 / 输入润色）。
  final ReplyMode mode;

  /// 润色风格（仅 inputPolish 模式有意义，contextReply 时为 null）。
  final PolishStyle? polishStyle;

  const SmartReplyState(this.mode, this.polishStyle);
}

/// 无输入 / 已清空 / 未触发 / 面板未打开 —— 内容体隐藏。
final class SmartReplyIdle extends SmartReplyState {
  const SmartReplyIdle(super.mode, [super.s]);
}

/// 预取 debounce 后 / 模型加载中 —— "AI 推理中..." + spinner。
final class SmartReplyLoading extends SmartReplyState {
  const SmartReplyLoading(super.mode, [super.s]);
}

/// 流结束定稿，候选列表。
final class SmartReplyReady extends SmartReplyState {
  /// 定稿候选列表。
  final List<SmartReplyCandidate> candidates;

  const SmartReplyReady(this.candidates, ReplyMode mode, [PolishStyle? s])
    : super(mode, s);
}

/// 异常透传（超时 / 推理失败 / 敏感词全过滤为空）。
final class SmartReplyError extends SmartReplyState {
  /// 用户可见错误文案。
  final String message;

  const SmartReplyError(this.message, ReplyMode mode, [PolishStyle? s])
    : super(mode, s);
}

/// AI 未启用 / 设备不支持 / 模型未加载。
///
/// [reason] 为 null 时隐藏（全局开关关 / 设备不支持）；
/// 非 null 时显示禁用态文案「AI 未启用 / 模型未加载」。
final class SmartReplyUnavailable extends SmartReplyState {
  /// 禁用原因（null 表示隐藏）。
  final String? reason;

  const SmartReplyUnavailable([
    this.reason,
    super.mode = ReplyMode.contextReply,
    super.s,
  ]);
}
