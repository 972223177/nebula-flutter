/// SSE（Server-Sent Events）`data:` 载荷行解析器（云端流式生成共享，P1）。
///
/// 供 [CustomRuntime]（OpenAI-compatible `/chat/completions` 流式）与
/// [AnthropicRuntime]（Messages API 流式）复用：输入原始字节流，输出每个
/// `data:` 行的载荷字符串（**不含** `data:` 前缀；`[DONE]` 等终止标记原样
/// 透传，由消费方自行判断）。
///
/// 设计要点：
/// - **跨 chunk 安全**：TCP chunk 边界不保证对齐行/UTF-8 码点，解析器内部
///   做行缓冲 + `utf8.decoder` 流式解码（部分多字节序列安全）。
/// - **协议容错**：`\r\n` / `\n` 行尾、`data:` 后无空格、`event:` / 空行 /
///   `:` 注释行（keep-alive 心跳）均正确跳过。
/// - **单事件损坏跳过**：本解析器只切行不解析 JSON，损坏 JSON 的容错归
///   消费方（单事件 `continue`，不中断整流）。
library;

import 'dart:convert';
import 'dart:typed_data';

/// 将原始 SSE 字节流转换为 `data:` 载荷行流。
///
/// 行缓冲跨 chunk 累积，仅输出完整行的载荷；流自然结束时缓冲区中未换行的
/// 尾部残片（协议上非法但容错）也作为载荷输出。
Stream<String> sseDataLines(Stream<Uint8List> byteStream) async* {
  // 字节级行缓冲：累积原始字节，仅在切出完整行后对该行字节做 UTF-8 解码，
  // 从而跨 chunk 的多字节码点安全（字节累积到完整行才解码）。
  final buffer = BytesBuilder(copy: false);
  await for (final chunk in byteStream) {
    buffer.add(chunk);
    final bytes = buffer.takeBytes();
    var start = 0;
    var newline = _indexOf(bytes, 0x0A, start);
    while (newline >= 0) {
      final lineBytes = bytes.sublist(start, newline);
      final payload =
          _dataPayloadOf(utf8.decode(lineBytes, allowMalformed: true));
      if (payload != null) yield payload;
      start = newline + 1;
      newline = _indexOf(bytes, 0x0A, start);
    }
    // 剩余未换行字节回到 buffer（下一 chunk 继续累积）。
    if (start < bytes.length) {
      buffer.add(bytes.sublist(start));
    }
  }
  // 尾部残片（无换行结束）：容错输出，避免丢最后一个事件。
  final tail = buffer.takeBytes();
  if (tail.isNotEmpty) {
    final payload =
        _dataPayloadOf(utf8.decode(tail, allowMalformed: true));
    if (payload != null) yield payload;
  }
}

/// 在 [bytes] 中从 [from] 起查找字节 [target] 的下标；未找到返回 -1。
int _indexOf(Uint8List bytes, int target, int from) {
  for (var i = from; i < bytes.length; i++) {
    if (bytes[i] == target) return i;
  }
  return -1;
}

/// 提取单行的 `data:` 载荷；非 data 行（`event:` / `:` 心跳 / 空行等）
/// 返回 null。兼容 `data:x`（无空格）与 `\r` 尾。
String? _dataPayloadOf(String rawLine) {
  var line = rawLine;
  if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
  if (!line.startsWith('data:')) return null;
  var payload = line.substring(5);
  if (payload.startsWith(' ')) payload = payload.substring(1);
  return payload;
}
