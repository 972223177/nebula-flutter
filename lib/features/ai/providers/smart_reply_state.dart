import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show LlmUnavailableReason;
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';

/// 智能回复状态机的唯一状态源（sealed 五态）。
///
/// 五态均携带 [mode]、[polishStyle] 与 [elapsed]，UI 的 SegmentedButton /
/// ChoiceChip 选中态及「推理耗时」均直接从 state 派生（不依赖 Notifier 私有
/// 字段），字段变更必须 emit 新 state 才能驱动 rebuild（[评审回填 HIGH-1]）。
///
/// [elapsed] 为本次推理耗时：仅在终端态（Ready / Error）携带实际值；Idle /
/// Loading / Unavailable 恒为 null（隐藏）。取消与切换模式会归零为 null，UI
/// 据此隐藏耗时（见 [SmartReplyNotifier] 的 `cancel` / `setMode`）。
///
/// b7 诚实终态：移除 `SmartReplyStreaming`，服务终态一次性产出，UI 仅呈现
/// Loading→Ready，不再用伪流式闪烁光标。
sealed class SmartReplyState {
  /// 当前回复模式（上下文回复 / 输入润色）。
  final ReplyMode mode;

  /// 润色风格（仅 inputPolish 模式有意义，contextReply 时为 null）。
  final PolishStyle? polishStyle;

  /// 本次推理耗时（终端态携带；Idle / Loading / Unavailable 为 null 隐藏）。
  final Duration? elapsed;

  const SmartReplyState(this.mode, this.polishStyle, [this.elapsed]);
}

/// 无输入 / 已清空 / 未触发 / 面板未打开 —— 内容体隐藏。
final class SmartReplyIdle extends SmartReplyState {
  const SmartReplyIdle(super.mode, [super.s, super.elapsed]);
}

/// 模型加载阶段（两阶段 Loading UI 区分用）。
enum ModelLoadStage {
  /// 冷加载（chat 模型首次 load）。
  loading,

  /// 模型已加载，即将生成（预热 / 推理启动前）。
  warming,

  /// 槽位切换中（chat ↔ embedding）。
  switching,

  /// 内存不足重试（OOM 门控触发，见 [OomException]）。
  oomRetry,
}

/// 预取 debounce 后 / 模型加载中 —— "AI 推理中..." + spinner。
///
/// 以 [stage] 区分 cold 加载 / 预热 / 槽位切换 / OOM 重试，驱动 [SmartReplyBar]
/// 的 `_ModelLoadingBody` 差异化展示。
final class SmartReplyModelLoading extends SmartReplyState {
  final ModelLoadStage stage;

  const SmartReplyModelLoading(
    this.stage,
    super.mode, [
    super.s,
    super.elapsed,
  ]);
}

/// 流结束定稿，候选列表。
final class SmartReplyReady extends SmartReplyState {
  /// 定稿候选列表。
  final List<SmartReplyCandidate> candidates;

  /// 润色跳过原因（仅 inputPolish 模式：模型判定原文无需润色时非 null）。
  /// 非 null 时 [candidates] 为空，UI 应展示原因而非候选列表。
  final String? skipReason;

  const SmartReplyReady(
    this.candidates,
    ReplyMode mode, [
    PolishStyle? s,
    Duration? elapsed,
    this.skipReason,
  ]) : super(mode, s, elapsed);
}

/// 异常透传（超时 / 推理失败 / 敏感词全过滤为空）。
final class SmartReplyError extends SmartReplyState {
  /// 用户可见错误文案。
  final String message;

  const SmartReplyError(
    this.message,
    ReplyMode mode, [
    PolishStyle? s,
    Duration? elapsed,
  ]) : super(mode, s, elapsed);
}

/// AI 未启用 / 设备不支持 / 模型未加载。
///
/// [reason] 为 null 时隐藏（全局开关关 / 设备不支持）；
/// 非 null 时显示禁用态文案「AI 未启用 / 模型未加载」。
final class SmartReplyUnavailable extends SmartReplyState {
  /// 禁用原因（null 表示隐藏）。
  final String? reason;

  /// 结构化不可用原因（本地/云端维度，null = 旧文案或隐藏）。
  ///
  /// UI 据此经 [llmGuidanceFor] 归一到引导目标（本地→模型设置、云端→AI 服务）
  /// 渲染对应按钮——替代按文案字符串猜跳转目标（云端未配置曾误跳模型设置页）。
  final LlmUnavailableReason? cause;

  const SmartReplyUnavailable(
    this.reason, [
    ReplyMode mode = ReplyMode.contextReply,
    PolishStyle? polishStyle,
    Duration? elapsed,
    this.cause,
  ]) : super(mode, polishStyle, elapsed);
}
