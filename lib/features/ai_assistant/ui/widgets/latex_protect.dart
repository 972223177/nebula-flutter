/// LaTeX 数学片段保护（方案 B：兜底避免公式乱码）。
///
/// 项目用 `flutter_markdown` 渲染回复，但它**不渲染 LaTeX**。模型输出
/// `$\frac{4}{9}$` 这类公式时，`\frac` 中的反斜杠会被 flutter_markdown 的
/// markdown 转义解析器吞掉（`\f` → `f`），显示成 `$frac{4}{9}$` 残缺乱码。
///
/// 本函数把 `$...$` / `$$...$$` 数学片段内的**单反斜杠** `\` 替换为 `\\`。
/// flutter_markdown 会把 `\\` 渲染为单个 `\`，从而保留 LaTeX 命令的反斜杠，
/// 使公式显示为完整字面量（如 `$\frac{4}{9}$`）而非残缺乱码。
///
/// 与 system prompt 的数学纯文本引导（`AiAssistantPrompts.mathOutput`）互补：
/// 引导是主（从源头让模型少输出 LaTeX），本函数是兜底（模型仍输出时保证不乱码）。
library;

/// 保护 Markdown 文本中的 LaTeX 数学片段。
String protectLatex(String text) {
  if (text.isEmpty) return text;
  // 匹配 `$...$` 或 `$$...$$` 数学片段（非贪婪，内容不含 `$`）。
  final pattern = RegExp(r'\$+([^$]+)\$+');
  return text.replaceAllMapped(pattern, (m) {
    final inner = m.group(1)!;
    // 仅替换「单反斜杠（后跟非反斜杠）」为 `\\`，避免把已转义的双反斜杠再翻倍。
    final protected = inner.replaceAll(RegExp(r'\\(?!\\)'), r'\\');
    return r'$' + protected + r'$';
  });
}
