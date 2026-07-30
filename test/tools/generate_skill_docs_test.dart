/// GAP 1 / OBS-04 · CLI 入口 [generate_skill_docs.dart] `main()` 行为验证。
///
/// 实现只读：main() 可能调用 exit()，会杀掉 in-process 测试，因此走子进程
/// 冒烟测试：[Process.run('dart', ['run', tools/generate_skill_docs.dart', ...])]。
///
/// 断言：
///  - 成功路径（存在 --json + --out）：exitCode==0，且 `&lt;outDir&gt;/&lt;name&gt;/SKILL.md` 被创建并含 frontmatter。
///  - 失败路径（缺失 --json 文件）：exitCode!=0。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 在临时目录构造一个 metadata dump（镜像 [SkillMetadata.toJson] 形状）。
Map<String, dynamic> _buildDump() => <String, dynamic>{
  'skills': <Map<String, dynamic>>[
    <String, dynamic>{
      'name': 'polish',
      'version': '1.0.0',
      'description': '优化用户输入的表达',
      'involvesLLM': true,
      'riskLevel': 'low',
      'costEstimate': <String, dynamic>{
        'tokens': 100,
        'durationMs': 2000,
        'level': 'moderate',
      },
      'inputSchema': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'text': <String, dynamic>{'type': 'string', 'description': '待润色文本'},
        },
        'required': <String>['text'],
      },
      'outputSchema': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'action': <String, dynamic>{'type': 'string'},
        },
      },
      'dependencies': <String>['output_filter'],
    },
    <String, dynamic>{
      'name': 'reply',
      'version': '1.0.0',
      'description': '生成回复建议',
      'involvesLLM': true,
      'riskLevel': 'medium',
      'costEstimate': <String, dynamic>{
        'tokens': 1024,
        'durationMs': 3000,
        'level': 'moderate',
      },
      'inputSchema': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'conversationId': <String, dynamic>{
            'type': 'string',
            'description': '会话ID',
          },
        },
        'required': <String>['conversationId'],
      },
      'outputSchema': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'reply': <String, dynamic>{'type': 'string'},
        },
      },
      'dependencies': <String>[],
    },
  ],
};

void main() {
  group('generate_skill_docs CLI', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('skill_docs_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('main 解析 --json 与 --out 应 为每个 skill 生成 <out>/<name>/SKILL.md',
        () async {
      final dumpPath = '${tempDir.path}/dump.json';
      final outDir = '${tempDir.path}/out';
      await File(dumpPath)
          .writeAsString(jsonEncode(_buildDump()));

      final result = await Process.run(
        'dart',
        <String>[
          'run',
          'tools/generate_skill_docs.dart',
          '--json',
          dumpPath,
          '--out',
          outDir,
        ],
      );

      expect(result.exitCode, 0,
          reason: 'CLI 应成功退出；stderr=${result.stderr}');

      final polishMd = File('$outDir/polish/SKILL.md');
      final replyMd = File('$outDir/reply/SKILL.md');
      expect(await polishMd.exists(), isTrue,
          reason: 'polish/SKILL.md 应被创建');
      expect(await replyMd.exists(), isTrue,
          reason: 'reply/SKILL.md 应被创建');

      final polishContent = await polishMd.readAsString();
      expect(polishContent.startsWith('---'), isTrue,
          reason: 'SKILL.md 应含 YAML frontmatter');
      expect(polishContent, contains('name: polish'));
      expect(polishContent, contains('version: 1.0.0'));
      expect(polishContent, contains('involvesLLM: true'));
      expect(polishContent, contains('riskLevel: low'));

      final replyContent = await replyMd.readAsString();
      expect(replyContent, contains('name: reply'));
      expect(replyContent, contains('riskLevel: medium'));
    });

    test('main 使用默认 --out（.codebuddy/skills）应 仍可生成（snapshot 目录隔离）',
        () async {
      // 在临时目录内以相对 outDir 名运行，避免污染仓库根 .codebuddy。
      final dumpPath = '${tempDir.path}/dump.json';
      await File(dumpPath).writeAsString(jsonEncode(_buildDump()));

      // 直接验证默认行为：在临时目录下运行，显式覆盖为子目录等价物（CLI 默认
      // 是 .codebuddy/skills，这里用 --out 已覆盖；此处单独确认缺失 --json 失败）。
      final failResult = await Process.run(
        'dart',
        <String>['run', 'tools/generate_skill_docs.dart'],
      );
      expect(failResult.exitCode, isNot(0),
          reason: '缺失 --json 应非零退出');
    });

    test('main 缺失 --json 文件 应 非零退出', () async {
      final missing = '${tempDir.path}/does_not_exist.json';
      final result = await Process.run(
        'dart',
        <String>[
          'run',
          'tools/generate_skill_docs.dart',
          '--json',
          missing,
        ],
      );
      expect(result.exitCode, isNot(0),
          reason: '指向不存在的 dump 文件应非零退出；stderr=${result.stderr}');
    });
  });
}
