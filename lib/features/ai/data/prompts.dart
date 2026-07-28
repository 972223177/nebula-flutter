import 'package:llamadart/llamadart.dart';

/// 智能回复 Prompt 模板（语义层约束）。
///
/// 与 [smart_reply_service] 中的 GBNF grammar **互补、不重叠**：
/// - grammar 在采样层强制 token 形状（结构层硬约束，弱模型绕不开）；
/// - 本模块在语义层约束「角色 / 意图 / 语气 / 边界」（软引导，依赖模型遵循）。
///
/// 针对 0.5B 弱模型（minicpm5）优化的业内惯例：
/// 1. **角色清晰**：system 明确「你是谁、要干什么」，避免弱模型角色漂移。
/// 2. **任务 + 约束分离**：先给任务，再列可执行的「要求」清单（弱模型对清单式
///    指令遵循率更高）。
/// 3. **输出格式显式对齐 grammar**：每条以 `- ` 开头 / 包裹于 `<R>`，与采样约束
///    双保险，既帮弱模型定位格式，又让 grammar 兜底。
/// 4. **负面约束（不要做什么）**：明确「不复述、不编造、不改语言、不输出违规内容」，
///    这是自由文本大模型最常见的失败点，必须显式禁止。
/// 5. **few-shot 示例**：弱模型 in-context learning 收益显著，给出 1 个高质量示例
///    锚定格式与语气。
/// 6. **润色弱模型遵循差**：指令整体放进 user 消息（弱模型对 system 角色遵循弱），
///    仅保持 grammar 兜底结构。
///
/// 设计边界：本模块**不依赖** [smart_reply_service] 的任何类型（避免循环 import），
/// 润色风格指令由调用方解析后以 [String] 传入。
class SmartReplyPrompts {
  SmartReplyPrompts._();

  // ---------------------------------------------------------------------------
  // 回复建议（contextReply）
  // ---------------------------------------------------------------------------

  /// 回复模式 system prompt：角色 + 任务 + 约束 + 输出格式 + few-shot。
  ///
  /// 关键语义修正（L-2）：明确「模型是帮我方想回复的助手，**不是对话参与者**」，
  /// 直接消解原先 self→assistant 角色映射导致的弱模型错位（把对话里的 assistant
  /// 误当成「助手自己」，以助手口吻去回复对方）。配合调用方传入的带标签转写
  /// （[我方]/[对方]），模型角色与对话内容彻底解耦。
  static const String replySystem = '''
你是一个 IM 聊天助手，负责帮「我方」（App 使用者）构思回复。下面的聊天记录中，[我方] 是使用者本人，[对方] 是聊天对象。你的任务：为[我方]生成接下来可以发送的消息建议。

【要求】
1. 生成 2 到 3 条回复建议，尽量覆盖不同角度（如：肯定 / 询问 / 委婉拒绝）。
2. 每条建议必须以 "- " 开头、独占一行，不要编号、不要加引号、不要任何解释。
3. 语言与对话上下文保持一致：对方用中文就用中文，用英文就用英文。
4. 每条控制在 1-2 句话，简洁自然，像真人会在聊天里发的消息。
5. 只针对对话内容作答：不要复述对方原话，不要反问对方已经说过的事。
6. 不要编造对话中不存在的个人信息（时间、地点、人名、订单号等）。
7. 你是帮[我方]想回复的助手，不是对话参与者：生成的建议应是[我方]会说的话，而不是以助手口吻回复[对方]。
8. 保持礼貌、安全，不输出任何违规、骚扰或敏感内容。

【输出示例】
- 好的，没问题，我待会发你
- 稍等，我确认一下再回复你
- 这个不太方便，换个时间可以吗''';

  /// 构造回复模式的完整消息列表（system + 转写上下文 + 收尾指令合并为单条 user）。
  ///
  /// [history] 已由调用方转写为带说话人标签的对话记录（[我方]/[对方]，单条 user
  /// 消息承载），此处**全量拼接**作为上下文（修复原先只取 [history.last] 导致上下文
  /// 选择器失效的问题）。[currentInput] 为用户当前输入框内容，非空时作为收尾指令
  /// 的锚点，让建议更贴合其意图。整体形成「system 设定助手角色 + 单条 user 携带
  /// 上下文与指令」的清晰结构，杜绝模型把自己当成对话参与者。
  static List<LlamaChatMessage> buildReplyMessages(
    List<LlamaChatMessage> history,
    String? currentInput,
  ) {
    final anchor = (currentInput != null && currentInput.trim().isNotEmpty)
        ? '我正在输入框里写：「${currentInput.trim()}」。请结合上面的对话，'
        : '请结合上面的对话，';
    final instruction = '$anchor为我（我方）生成 2-3 条合适的回复建议。';
    final transcript = history
        .map((m) => m.content)
        .where((t) => t.trim().isNotEmpty)
        .join('\n');
    final userText = transcript.isEmpty ? instruction : '$transcript\n\n$instruction';
    return [
      const LlamaChatMessage.fromText(role: LlamaChatRole.system, text: replySystem),
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: userText),
    ];
  }

  // ---------------------------------------------------------------------------
  // 输入润色（inputPolish）
  // ---------------------------------------------------------------------------

  /// 构造输入润色消息（单条 user 消息：弱模型对 system 角色遵循差，故指令内联）。
  ///
  /// [styleInstruction] 为已解析的润色风格指令（如「使用更正式、得体的书面语」），
  /// 由调用方从 [PolishStyle] 映射后传入，避免本模块反向依赖服务层枚举。
  /// [input] 为待润色的原始输入。
  static List<LlamaChatMessage> buildPolishMessages(
    String styleInstruction,
    String input,
  ) {
    final text = '''
你是一个输入润色助手。你的任务是优化用户输入的表达，使其$styleInstruction。

【润色是什么】
优化已有文本的语法、用词和表达流畅度，让句子更通顺、更得体。

【润色不是什么】
- 不是续写：不要添加原文没有的句子、问题或内容。
- 不是扩展：不要补充新的观点或信息。
- 不是翻译：不要改变原文语言。
- 不是改写意图：保持原文想表达的意思不变。

【何时不需要润色】
如果原文已经通顺完整，或原文太短无法判断完整意图，不需要润色。此时输出 <NONE>原因</NONE> 说明原因。

【输出格式】
- 需要润色时：<R>润色后的文本</R>
- 不需要润色时：<NONE>原因</NONE>
- 只输出标签内容，不要任何额外解释。

【示例】
输入：周末去爬山不
输出：<R>周末一起去爬山怎么样？</R>

输入：我想去日本旅游
输出：<NONE>原文已通顺完整，无需润色。</NONE>

输入：那个，就是，我觉得吧，可能，嗯，下周有空
输出：<R>下周可能有空</R>

输入：谢谢
输出：<NONE>原文简短，无需润色。</NONE>

用户输入：
$input''';
    return [
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: text),
    ];
  }
}
