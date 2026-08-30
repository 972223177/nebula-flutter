/// 输入验证与过滤服务。
class InputSanitizer {
  static const int kMaxLength = 4000;
  static final _zeroWidth = RegExp(r'[\u200B-\u200F\uFEFF\u00AD\u2060]');
  static final _control = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  /// 注入标记正则：Llama 全家族 chat-template 关键字 + 大小写不敏感。
  ///
  /// ## 为什么覆盖这么多 token
  ///
  /// 如果用户输入原样包含这些标记，模型（Llama2/3 系列使用 raw text completion
  /// 或简单 chat template）会误识别为系统控制 token，导致 prompt injection。
  ///
  /// ### Llama2
  /// - `[INST]` / `[/INST]`：chat 边界
  /// - `<<SYS>>` / `<</SYS>>`：system prompt 包装
  ///
  /// ### Llama3 / 3.1 / 3.2
  /// - `<|begin_of_text|>` / `<|end_of_text|>`：文本起止
  /// - `<|start_header_id|>` / `<|end_header_id|>`：角色段起止
  /// - `<|eot_id|>`：turn 结束
  /// - `<|reserved_special_token*|>`：预留扩展
  ///
  /// ## 大小写不敏感
  /// 部分 Llama 实现对大小写不敏感（如 early 版本的 Llama.cpp），用户输入
  /// `[inst]` / `<|Begin_Of_Text|>` 同样能触发误识别。
  static final _injection = RegExp(
    [
      // Llama2
      r'\[/?INST\]',
      r'<</?SYS>>',
      // Llama3
      r'<\|begin_of_text\|>',
      r'<\|end_of_text\|>',
      r'<\|start_header_id\|>',
      r'<\|end_header_id\|>',
      r'<\|eot_id\|>',
      r'<\|reserved_special_token\w*\|>',
    ].join('|'),
    caseSensitive: false,
  );

  /// 输入校验 + 净化。失败抛出 [InputRejectedException]。
  String validate(String text) {
    if (text.isEmpty) throw const InputRejectedException('消息不能为空');
    final cleaned = text
        .replaceAll(_injection, '')
        .replaceAll(_zeroWidth, '')
        .replaceAll(_control, '')
        .replaceAll(RegExp(r'\n{4,}'), '\n\n\n');
    if (cleaned.trim().isEmpty) throw const InputRejectedException('消息不能为纯空白');
    return cleaned.length > kMaxLength
        ? cleaned.substring(0, kMaxLength)
        : cleaned;
  }
}

/// 输入被拒绝异常。
class InputRejectedException implements Exception {
  final String message;
  const InputRejectedException(this.message);

  @override
  String toString() => message;
}
