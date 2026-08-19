import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';
import 'package:nebula_flutter/core/services/llm/schema/grounding_checker.dart';

void main() {
  const checker = GroundingChecker();

  group('GroundingChecker.coverage', () {
    test('回答完整转述工具结果时覆盖率高', () {
      final results = [const ToolResult(name: 'weather', output: '北京 28°C 晴')];
      // 回答包含天气结果关键内容。
      final c = checker.coverage('北京今天 28 度，天气晴朗', results);
      expect(c, greaterThan(0.6));
    });

    test('回答完全脱离工具结果时覆盖率低', () {
      final results = [const ToolResult(name: 'weather', output: '北京 28°C 晴')];
      // 回答完全没提工具结果内容。
      final c = checker.coverage('我不太确定，请明天再问', results);
      expect(c, lessThan(0.4));
    });

    test('空工具结果返回 1.0（纯文本轮不误拦）', () {
      expect(checker.coverage('任何回答', const []), 1.0);
    });

    test('空回答返回 0.0（无可验证内容）', () {
      final results = [const ToolResult(name: 'weather', output: '北京 28°C 晴')];
      expect(checker.coverage('  ', results), 0.0);
    });

    test('Map 工具结果（多字段）展平后参与覆盖', () {
      final results = [
        const ToolResult(
          name: 'weather',
          output: {'formatted': '北京 28°C', 'city': '北京'},
        ),
      ];
      final c = checker.coverage('北京今天 28 度', results);
      expect(c, greaterThan(0.5));
    });

    test('多工具结果整合回答时覆盖各工具关键信息', () {
      final results = [
        const ToolResult(name: 'web_search', output: 'AI 新闻：Nebula 发布新版本'),
        const ToolResult(name: 'weather', output: '深圳 29°C 多云'),
      ];
      // 回答综合了两个工具的信息。
      final c = checker.coverage('Nebula 发布新版本，深圳今天 29 度多云', results);
      expect(c, greaterThan(0.5));
    });

    test('只转述部分工具结果时覆盖率下降', () {
      final results = [
        const ToolResult(name: 'web_search', output: 'AI 新闻：Nebula 发布新版本'),
        const ToolResult(name: 'weather', output: '深圳 29°C 多云'),
      ];
      // 只提了天气，完全没提搜索结果的 AI 新闻。
      final c = checker.coverage('深圳今天 29 度多云', results);
      expect(c, lessThan(0.7));
    });

    test('工具结果无可提取 bigram（纯数字/空）返回 1.0（不误拦）', () {
      final results = [const ToolResult(name: 'x', output: '123')];
      expect(checker.coverage('答案是 123', results), 1.0);
    });

    // 通用性：外部服务多样化（web_search 含 items、深层嵌套、无 formatted），
    // grounding 应聚焦核心内容，不因结构复杂/噪声 token 而误拦忠实回答。
    test('嵌套 items 结构化结果（web_search）优先取 formatted 摘要，不被长 snippet 稀释', () {
      final results = [
        const ToolResult(
          name: 'web_search',
          output: {
            'formatted': 'Nebula 发布新版本',
            'items': [
              {
                'title': 'Nebula 发布新版本，性能提升',
                'snippet': '这是一段很长的搜索摘要描述，包含许多详细的补充文字信息。',
                'url': 'https://example.com/very/long/url/path',
              },
            ],
          },
        ),
      ];
      // 忠实转述 formatted 摘要的核心内容 → 覆盖率高，不误拦。
      final c = checker.coverage('Nebula 发布了新版本', results);
      expect(c, greaterThan(0.5));
    });

    test('无 formatted 的嵌套 Map/List 递归提取叶子值参与覆盖', () {
      final results = [
        const ToolResult(
          name: 'task',
          output: {
            'result': [
              {'title': '完成登录页', 'status': '已完成'},
            ],
          },
        ),
      ];
      // 回答覆盖嵌套 item 的叶子值。
      final c = checker.coverage('登录页任务已完成', results);
      expect(c, greaterThan(0.4));
    });

    test('深层 List 工具结果提取 item 内容', () {
      final results = [
        const ToolResult(
          name: 'stock',
          output: [
            {'symbol': 'NEB', 'price': '128'},
          ],
        ),
      ];
      final c = checker.coverage('NEB 价格 128', results);
      expect(c, greaterThan(0.4));
    });

    test('多服务混合结果（天气 + 搜索）整合回答覆盖核心，不互相稀释', () {
      final results = [
        const ToolResult(name: 'weather', output: {'formatted': '北京 28°C 晴'}),
        const ToolResult(
          name: 'web_search',
          output: {'formatted': 'Nebula 发布新版本'},
        ),
      ];
      // 回答综合两个服务的 formatted 摘要。
      final c = checker.coverage('北京 28 度晴，Nebula 发布新版本', results);
      expect(c, greaterThan(0.5));
    });
  });

  group('GroundingChecker.isGrounded', () {
    test('覆盖率达标返回 true', () {
      final results = [const ToolResult(name: 'weather', output: '北京 28°C 晴')];
      expect(checker.isGrounded('北京今天 28 度，天气晴朗', results), isTrue);
    });

    test('覆盖率过低返回 false（触发降级）', () {
      final results = [const ToolResult(name: 'weather', output: '北京 28°C 晴')];
      expect(checker.isGrounded('我不太确定', results), isFalse);
    });

    test('空工具结果恒 true（不误拦）', () {
      expect(checker.isGrounded('任何回答', const []), isTrue);
    });

    test('阈值可调：更严格阈值导致更多不通过', () {
      final results = [const ToolResult(name: 'weather', output: '北京 28°C 晴')];
      final partial = '北京今天 28 度';
      expect(checker.isGrounded(partial, results, threshold: 0.3), isTrue);
      expect(checker.isGrounded(partial, results, threshold: 0.9), isFalse);
    });
  });
}
