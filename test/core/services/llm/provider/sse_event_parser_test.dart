import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/provider/sse_event_parser.dart';

/// 将字符串按任意 [chunkSizes] 切成 Uint8List 字节流（模拟 TCP chunk 边界，
/// 测试跨 chunk 行/UTF-8 码点安全）。
Stream<Uint8List> _chunked(
  String raw, {
  List<int>? chunkSizes,
}) async* {
  final bytes = utf8.encode(raw);
  if (chunkSizes == null) {
    yield Uint8List.fromList(bytes);
    return;
  }
  var i = 0;
  for (final size in chunkSizes) {
    if (i >= bytes.length) break;
    final end = (i + size).clamp(0, bytes.length);
    yield Uint8List.fromList(bytes.sublist(i, end));
    i = end;
  }
  if (i < bytes.length) {
    yield Uint8List.fromList(bytes.sublist(i));
  }
}

Future<List<String>> _collect(String raw, {List<int>? chunkSizes}) =>
    sseDataLines(_chunked(raw, chunkSizes: chunkSizes)).toList();

void main() {
  group('sseDataLines 基础', () {
    test('单 data 行应解析出载荷', () async {
      expect(await _collect('data: hello\n\n'), ['hello']);
    });

    test('data: 无空格也应解析', () async {
      expect(await _collect('data:hello\n'), ['hello']);
    });

    test('多个事件应全部解析', () async {
      expect(
        await _collect('data: {"a":1}\n\ndata: {"b":2}\n\n'),
        ['{"a":1}', '{"b":2}'],
      );
    });

    test('[DONE] 原样透传', () async {
      expect(await _collect('data: [DONE]\n\n'), ['[DONE]']);
    });

    test('event:/空行/心跳注释行应被忽略', () async {
      expect(
        await _collect('event: message\ndata: x\n\n:\n\n\n'),
        ['x'],
      );
    });

    test('\\r\\n 行尾应正确剥离', () async {
      expect(await _collect('data: hello\r\n\r\n'), ['hello']);
    });

    test('空输入应产出空流', () async {
      expect(await _collect(''), isEmpty);
    });
  });

  group('sseDataLines 跨 chunk 安全', () {
    test('行被切成两半也应完整解析', () async {
      expect(
        await _collect('data: {"a":1}\n\ndata: {"b":2}\n\n',
            chunkSizes: [8, 8, 8, 8, 8]),
        ['{"a":1}', '{"b":2}'],
      );
    });

    test('UTF-8 多字节字符跨 chunk 边界不应乱码', () async {
      // '你' 3 字节；1 字节一拆强制跨码点。
      final raw = 'data: 你好\n';
      final out = await _collect(raw, chunkSizes: [1, 1, 1, 1, 1, 1, 1]);
      expect(out, ['你好']);
    });
  });

  group('sseDataLines 尾部残片', () {
    test('流自然结束无换行的尾部 data 行应容错输出', () async {
      expect(await _collect('data: tail-no-newline'), ['tail-no-newline']);
    });

    test('普通文本尾部残片（非 data）应忽略', () async {
      expect(await _collect('data: x\n\njunk'), ['x']);
    });
  });
}
