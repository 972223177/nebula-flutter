import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai/data/output_filter.dart';

/// 固定词库（不读真实 assets / 不联网，直接注入 [OutputFilter.initialWords]）。
const _sampleWords = ['暴力', '色情', '广告'];

void main() {
  group('OutputFilter 敏感词过滤', () {
    test('filter 应 将命中词逐字打码为 *', () async {
      final f = OutputFilter(initialWords: ['暴力', '色情']);
      final out = await f.filter('这是暴力内容');

      expect(out, '这是**内容');
    });

    test('filter 应 移除零宽字符后仍能命中（防绕过）', () async {
      final f = OutputFilter(initialWords: _sampleWords);
      // 攻击者在「暴力」间插入零宽字符试图绕过 AC 匹配。
      final out = await f.filter('这是暴\u200B力文本');

      expect(out, '这是**文本');
    });

    test('filter 无命中 应 原样返回（NFKC 归一化不破坏正常文本）', () async {
      final f = OutputFilter(initialWords: _sampleWords);
      final out = await f.filter('正常的聊天回复');

      expect(out, '正常的聊天回复');
    });

    test('未加载词库时 filter 应 原样返回（退化为不过滤，保证服务可用）', () async {
      final f = OutputFilter(); // 空词库
      final out = await f.filter('这是暴力内容');

      expect(out, '这是暴力内容');
    });

    test('setWords 热更新 应 使新词生效、旧词失效', () async {
      final f = OutputFilter();
      expect(await f.filter('暴力'), '暴力'); // 初始空词库不过滤

      f.setWords(['暴力']);
      expect(await f.filter('暴力'), '**'); // 注入后命中

      f.setWords(const []);
      expect(await f.filter('暴力'), '暴力'); // 重新清空后失效
    });
  });

  group('OutputFilter.setWordsInBackground (启动链路 P0-2′)', () {
    test('后台 isolate 构建 应 使新词生效（结果跨 isolate 传回）', () async {
      final f = OutputFilter();
      await f.setWordsInBackground(['暴力', '色情']);

      expect(await f.filter('这是暴力内容'), '这是**内容');
    });

    test('并发重建 应 仅最新一次生效（代数守卫丢弃过期结果）', () async {
      final f = OutputFilter();
      // 两次构建并发发起（第一次不 await）：无论完成顺序如何，
      // 最终态必须以最后一次调用为准。
      final first = f.setWordsInBackground(['旧词']);
      await f.setWordsInBackground(['新词']);
      await first;

      expect(await f.filter('新词'), '**');
      expect(await f.filter('旧词'), '旧词',
          reason: '先发后到的过期词表不得覆盖最新词表');
    });

    test('空词库 后台清空 应 退化为不过滤', () async {
      final f = OutputFilter();
      await f.setWordsInBackground(['暴力']);
      expect(await f.filter('暴力'), '**');

      await f.setWordsInBackground(const []);
      expect(await f.filter('暴力'), '暴力');
    });
  });

  group('OutputFilter 候选解析与长度', () {
    test('parseCandidates 应 按空行切分、去编号前缀与解释行', () {
      final f = OutputFilter(initialWords: _sampleWords);
      final raw = '1. 回复一\n\n2. 回复二\n\n注：仅供参考说明';
      final cands = f.parseCandidates(raw);

      expect(cands, <String>['回复一', '回复二']);
    });

    test('enforceLength 超长 应 截断并追加 …', () {
      final f = OutputFilter(initialWords: _sampleWords);
      final out = f.enforceLength('a' * 250, maxChars: 200);

      expect(out.length, 201);
      expect(out.endsWith('…'), isTrue);
    });

    test('enforceLength 不超长 应 原样返回', () {
      final f = OutputFilter(initialWords: _sampleWords);
      expect(f.enforceLength('短文本'), '短文本');
    });

    test('injectAiTag 应 在末尾追加 AIGC 合规标识', () {
      final f = OutputFilter(initialWords: _sampleWords);
      expect(f.injectAiTag('hi'), 'hi\n\n[AI] 由 AI 生成，仅供参考');
    });

    test('process 应 filter 后取首条候选并经长度限制', () async {
      final f = OutputFilter(initialWords: ['暴力']);
      // 「暴力」命中打码，按空行切分取首条候选「**内容」。
      final raw = '暴力内容\n\n1. 回复一\n\n2. 回复二';
      final out = await f.process(raw);

      expect(out, '**内容');
    });
  });
}
