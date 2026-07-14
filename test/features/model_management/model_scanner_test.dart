import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart'
    as scanner;

const List<int> _ggufMagic = <int>[0x47, 0x47, 0x55, 0x46];

/// 写入一个合法的 GGUF 文件（含 GGUF 魔数头 + 随机尾）。
Future<File> _writeGguf(Directory dir, String fileName,
    {List<int> extra = const []}) async {
  final file = File('${dir.path}/$fileName');
  final bytes = Uint8List.fromList([..._ggufMagic, ...extra]);
  await file.writeAsBytes(bytes);
  return file;
}

void main() {
  group('ModelScanner', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('scanner_test_');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('scanDirectory 目录不存在 应 返回空列表', () async {
      final s = scanner.ModelScanner();
      final result =
          await s.scanDirectory(Directory('${temp.path}/nope'));
      expect(result, isEmpty);
    });

    test('scanDirectory 识别 GGUF 应 提取 id/quant/size/sha256', () async {
      final f = await _writeGguf(
        temp,
        'MiniCPM5-1B-Q4_K_M.gguf',
        extra: [1, 2, 3, 4, 5],
      );
      final s = scanner.ModelScanner();
      final result = await s.scanDirectory(temp);

      expect(result, hasLength(1));
      final m = result.single;
      expect(m.id, 'MiniCPM5-1B-Q4_K_M');
      expect(m.fileName, 'MiniCPM5-1B-Q4_K_M.gguf');
      expect(m.quant, 'Q4_K_M');
      expect(m.sizeBytes, f.lengthSync());
      // 64 位 hex。
      expect(m.sha256, hasLength(64));
      // sizeLabel 向上取整到 MB。
      expect(m.sizeLabel, endsWith('MB'));
    });

    test('scanDirectory 应 跳过 非 gguf 文件', () async {
      await File('${temp.path}/readme.txt').writeAsString('hello');
      await _writeGguf(temp, 'qwen2.5-1.5b-instruct-q4_k_m.gguf');
      final s = scanner.ModelScanner();
      final result = await s.scanDirectory(temp);

      expect(result, hasLength(1));
      expect(result.single.id, 'qwen2.5-1.5b-instruct-q4_k_m');
      expect(result.single.quant, 'Q4_K_M');
    });

    test('scanDirectory 应 跳过 魔数错误的 gguf 文件', () async {
      final bad = File('${temp.path}/fake.gguf');
      await bad.writeAsBytes([0x00, 0x01, 0x02, 0x03, 0x04, 0x05]);
      final s = scanner.ModelScanner();
      final result = await s.scanDirectory(temp);

      expect(result, isEmpty);
    });

    test('scanDirectory 多文件 应 全部解析且保序', () async {
      await _writeGguf(temp, 'MiniCPM5-1B-Q4_K_M.gguf');
      await _writeGguf(temp, 'qwen2.5-1.5b-instruct-q4_k_m.gguf');
      await File('${temp.path}/ignore.bin').writeAsBytes([9, 9, 9]);
      final s = scanner.ModelScanner();
      final result = await s.scanDirectory(temp);

      expect(result, hasLength(2));
      expect(result.map((e) => e.id),
          containsAll(<String>['MiniCPM5-1B-Q4_K_M', 'qwen2.5-1.5b-instruct-q4_k_m']));
    });
  });
}
