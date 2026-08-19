/// GroundingChecker：Synthesizer 忠实度校验器（纯函数）。
///
/// 计算模型最终回答对「本轮 ReAct 已执行工具结果」的**忠实度**，用于拦截
/// 内容正确性风险（区别于 [SchemaParser] 只校验输出结构/格式）：
///
/// - **忠实转述**：模型应基于工具结果作答，逐项转述关键信息；
/// - **防编造**：回答不应脱离工具结果自由发挥（模型可能跳过工具结果、
///   遗漏关键数据、甚至编造工具未返回的事实）。
///
/// 实现用 **token 块覆盖**：把工具结果文本按空白/标点切分为语义 token（中文
/// 短语 / 英文词 / 数字），判定模型回答是否覆盖了这些 token。覆盖判定宽松
///（对表述变体稳健）：多字 token 只要回答包含其**任一** 2-gram，单字 token
/// 只要回答包含该字符，即视为被覆盖。零依赖、embedding 未就绪也可用。
///
/// 定位为**安全网，非质量强约束**：低阈值 + 空结果/空回答短路，只拦"明显
/// 未基于工具结果"的极端情况，避免强模型被频繁误拦。
///
/// 本文件为纯 Dart，**不 import package:flutter**，保证可在无 Flutter 依赖的
/// 测试文件独立使用（与 schema 层其余文件一致）。
library;

import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';

/// Synthesizer 忠实度校验器。
class GroundingChecker {
  const GroundingChecker();

  /// 模型回答对工具结果的忠实度（0~1）。
  ///
  /// 算法：把各工具结果文本切分为 **token 块**（按空白/标点分隔，见
  /// [_tokenize]），统计被模型回答覆盖的 token 比例。token 覆盖判定宽松
  /// （[__tokenCovered]），对"28°C" vs "28 度"、"晴" vs "晴朗"等表述变体稳健，
  /// 避免对忠实转述但措辞不同造成误拦。
  ///
  /// - 空工具结果列表 → 返回 `1.0`（无工具可校验，视为忠实，不误拦纯文本轮）；
  /// - 空/空串回答 → 返回 `0.0`（无可验证内容，视为不忠实）；
  /// - 工具结果无可切分 token（如纯标点）→ 返回 `1.0`（不误拦）。
  double coverage(String answer, List<ToolResult> results) {
    final trimmed = answer.trim();
    if (trimmed.isEmpty) return 0.0;
    if (results.isEmpty) return 1.0;

    var totalTokens = 0;
    var matchedTokens = 0;
    for (final r in results) {
      final text = _resultToText(r.output);
      if (text.isEmpty) continue;
      for (final t in _tokenize(text)) {
        totalTokens++;
        if (_tokenCovered(t, trimmed)) matchedTokens++;
      }
    }
    // 工具结果无可切分 token（totalTokens == 0）→ 视为忠实，不误拦。
    if (totalTokens == 0) return 1.0;
    return matchedTokens / totalTokens;
  }

  /// 是否通过忠实度校验（覆盖率 ≥ [threshold]）。
  ///
  /// 空工具结果 / 工具结果无可切分 token → 恒 true（安全网不误拦）。
  bool isGrounded(
    String answer,
    List<ToolResult> results, {
    double threshold = 0.4,
  }) {
    return coverage(answer, results) >= threshold;
  }

  /// 把文本切分为语义 token 块（按空白/常见标点分隔）。
  ///
  /// - 保留中文连续字符（无空格分词下中文短语整体作为一个 token，如"天气晴朗"）；
  /// - 英文/数字连续段作为 token；`°C` 等附号并入相邻数字/字母段。
  /// 结果小写化（大小写不敏感匹配）。
  static List<String> _tokenize(String text) {
    final normalized = text.toLowerCase();
    return normalized
        .split(RegExp(r'[\s\p{P}\p{S}]+', unicode: true))
        .where((t) => t.isNotEmpty)
        .toList();
  }

  /// 判定回答 [answer] 是否覆盖 token [token]。
  ///
  /// 宽松匹配，对表述变体稳健：
  /// - 多字 token（≥2 字符）：回答包含其**任一 2-gram**（相邻 2 字符）即覆盖，
  ///   如 token "28°C" 回答含 "28" 即覆盖；token "晴朗" 回答含 "晴朗"/"晴" 邻近
  ///   （如"天气晴朗"含"晴朗"）即覆盖；
  /// - 单字 token：回答包含该字符即覆盖（如 "晴" vs 回答 "晴朗"）。
  static bool _tokenCovered(String token, String answer) {
    if (token.length >= 2) {
      for (var i = 0; i + 1 < token.length; i++) {
        if (answer.contains(token.substring(i, i + 2))) return true;
      }
      return false;
    }
    return answer.contains(token);
  }

  /// 递归展平工具输出为可提取 token 的文本（**通用，不限具体工具/服务**）。
  ///
  /// 外部服务种类会持续增多（weather / web_search / geo_ip / 未来更多），输出
  /// 形态各异：扁平 Map（天气 `{'formatted': '北京 28°C'}`）、含 items 数组的
  /// 结构化结果（web_search `{'formatted': ..., 'items': [{title, snippet, url}]}`）、
  /// 大段文本等。本方法：
  ///
  /// 1. **优先取 `formatted` 摘要字段**（项目工具统一约定）——天然聚焦核心内容，
  ///    避免长结构化结果（如 items 内大段 snippet）的噪声 token 稀释覆盖率；
  /// 2. 无 `formatted` 时**递归**提取所有叶子字符串 value（含嵌套 Map/List 内
  ///    对象的字段值），确保深层结构也能提取到可校验 token；
  /// 3. 不抛出、不改变原始结果，纯展平。
  static String _resultToText(Object? output) {
    if (output is String) return output;
    if (output is Map) {
      // 优先取 `formatted`（工具输出统一摘要字段，见 docs/backend-protocol.md）。
      final formatted = output['formatted'];
      if (formatted is String && formatted.isNotEmpty) return formatted;
      return output.values.map(_resultToText).where((s) => s.isNotEmpty).join(' ');
    }
    if (output is List) {
      return output.map(_resultToText).where((s) => s.isNotEmpty).join(' ');
    }
    return output?.toString() ?? '';
  }
}
