import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/context_compressor.dart';

/// ContextCompressor 纯函数测试。
///
/// 不调用真实 LLM：用空 stream 的 Fake ModelManager 替代，
/// 这样可验证 compressor 的"短路"逻辑（短列表不压缩、硬裁剪 fallback 等）。
class _FakeModelManager implements ModelManager {
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    // 测试场景都不走 _softCompress（短列表 / 强制走硬裁剪路径）
    return const Stream<String>.empty();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 返回非空摘要流的 Fake ModelManager，用于真正走到 _softCompress 路径。
///
/// [summaryText] 即 LLM 生成的摘要文本（connect 多段后拼接）。
class _SummaryFakeModelManager implements ModelManager {
  _SummaryFakeModelManager([this.summaryText = '这是对话的摘要']);

  final String summaryText;

  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    // 返回非空流 → _summarize 得到真实摘要 → 走到 _softCompress 生成 system 摘要消息。
    return Stream<String>.value(summaryText);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

ContextCompressor newCompressor() => ContextCompressor(_FakeModelManager());

AssistantSessionMessage mkMsg(String content, {int idx = 0}) {
  return AssistantSessionMessage(
    id: 'm$idx',
    userId: 'u1',
    sessionId: 's1',
    role: AssistantMessageRole.user,
    content: content,
    createdAt: idx * 1000,
    tokenCount: 5,
  );
}

void main() {
  group('ContextCompressor 纯函数契约', () {
    test('消息列表足够短时应原样返回', () async {
      final compressor = newCompressor();
      final messages = List.generate(5, (i) => mkMsg('msg$i', idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 2048,
        systemPromptTokens: 100,
      );
      expect(result, same(messages), reason: '未压缩时返回原列表同一引用');
    });

    test('不应修改输入列表', () async {
      final compressor = newCompressor();
      final messages = List.generate(5, (i) => mkMsg('msg$i', idx: i));
      await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 2048,
        systemPromptTokens: 100,
      );
      expect(messages, hasLength(5));
      for (var i = 0; i < 5; i++) {
        expect(messages[i].content, 'msg$i');
      }
    });
  });

  group('ContextCompressor 硬裁剪 fallback', () {
    test('token 超大时应只保留最近 6 条（keepPairs=3）', () async {
      final compressor = newCompressor();
      // 用 'a' * 1000 让 token 估算超大
      final messages =
          List.generate(20, (i) => mkMsg('a' * 1000, idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1, // 必触发硬裁剪（不会触发 _softCompress 因为 estimated + 200 > maxTokens）
        systemPromptTokens: 0,
      );
      expect(result, hasLength(6));
      // 保留最近 6 条
      expect(result.last.content, 'a' * 1000);
      expect(result.first.content, 'a' * 1000);
      expect(result[5].id, 'm19');
    });

    test('硬裁剪保留下来的消息应包含最近 6 条', () async {
      final compressor = newCompressor();
      final messages = List.generate(20, (i) => mkMsg('m$i', idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1,
        systemPromptTokens: 0,
      );
      expect(result.map((m) => m.id), ['m14', 'm15', 'm16', 'm17', 'm18', 'm19']);
    });
  });

  group('ContextCompressor 返回纯数据', () {
    test('返回 List<AssistantSessionMessage> 不是 db 相关类型', () async {
      final compressor = newCompressor();
      final messages = List.generate(20, (i) => mkMsg('y' * 50, idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1,
        systemPromptTokens: 0,
      );
      expect(result, isA<List<AssistantSessionMessage>>());
      for (final m in result) {
        expect(m, isA<AssistantSessionMessage>());
      }
    });

    test('压缩后不修改原消息（返回新列表）', () async {
      final compressor = newCompressor();
      final messages = List.generate(20, (i) => mkMsg('z$i', idx: i));
      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: 1,
        systemPromptTokens: 0,
      );
      // 原 messages 仍然有 20 条
      expect(messages, hasLength(20));
      // 返回的 result 与 messages 是不同 List 实例
      expect(result, isNot(same(messages)));
    });
  });

  group('ContextCompressor 软压缩 persona 定域摘要 (IN-04)', () {
    // 每条约 75 token（50 个中文），12 条合计 ≈ 900 token。
    // 选取 maxTokens=1100：0.8*1100=880 < 900 触发软压缩；
    // 900+200=1100 ≤ 1100 不触发硬裁剪预检（走真实 _softCompress 路径）。
    const bigContent = '这是一段足够长的对话内容用来把整体token估算推过软压缩阈值'
        '从而真正走到调用LLM生成摘要的软压缩分支而不是硬裁剪fallback路径上验证摘要';
    const summaryMaxTokens = 1300;

    /// 构造长消息列表，使 estimated 落在 (maxTokens*0.8, maxTokens-200] 区间：
    /// 既超过软压缩阈值（走 _softCompress），又不超过硬裁剪预检（不降级）。
    List<AssistantSessionMessage> longMessages(int count) {
      // _estimateTotal 基于 content 估算，与 mkMsg 的 tokenCount 字段无关。
      return List.generate(count, (i) => mkMsg(bigContent, idx: i));
    }

    test(r'软压缩应产出 id=system_summary_$personaId 的 system 摘要', () async {
      final compressor = ContextCompressor(_SummaryFakeModelManager());
      final messages = longMessages(12); // > keepPairs*2(8) 才会真正压缩

      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: summaryMaxTokens,
        systemPromptTokens: 0,
        personaId: 'pX',
      );

      // 必须走软压缩路径：首条为 system 角色摘要消息。
      final systemMsgs = result.where((m) => m.role == AssistantMessageRole.system);
      expect(systemMsgs, isNotEmpty,
          reason: '软压缩应产出一条 system 角色摘要消息');
      final summary = systemMsgs.first;
      expect(summary.id, 'system_summary_pX',
          reason: '摘要 id 必须按 personaId 定域');
      // 首条即摘要，且保留最近 keepPairs*2=8 条。
      expect(result.first.id, 'system_summary_pX');
      expect(result, hasLength(9), reason: 'system 摘要 + 最近 8 条');
    });

    test('不同 personaId 产出不同摘要 id（不跨人格碰撞）', () async {
      final a = ContextCompressor(_SummaryFakeModelManager('摘要A'));
      final b = ContextCompressor(_SummaryFakeModelManager('摘要B'));

      final msgsA = longMessages(12);
      final msgsB = longMessages(12);

      final resA = await a.compressIfNeeded(
        messages: msgsA,
        maxTokens: summaryMaxTokens,
        systemPromptTokens: 0,
        personaId: 'pA',
      );
      final resB = await b.compressIfNeeded(
        messages: msgsB,
        maxTokens: summaryMaxTokens,
        systemPromptTokens: 0,
        personaId: 'pB',
      );

      final idA = resA.firstWhere((m) => m.role == AssistantMessageRole.system).id;
      final idB = resB.firstWhere((m) => m.role == AssistantMessageRole.system).id;
      expect(idA, 'system_summary_pA');
      expect(idB, 'system_summary_pB');
      expect(idA, isNot(equals(idB)),
          reason: '不同人格的摘要 id 不应相同，避免主键/上下文碰撞');
      // 不同人格的摘要内容也应各自独立（per-persona 定域）。
      final contentA =
          resA.firstWhere((m) => m.role == AssistantMessageRole.system).content;
      final contentB =
          resB.firstWhere((m) => m.role == AssistantMessageRole.system).content;
      expect(contentA, '摘要A');
      expect(contentB, '摘要B');
    });

    test('personaId 为空时回退到 system_summary（无定域后缀）', () async {
      final compressor = ContextCompressor(_SummaryFakeModelManager());
      final messages = longMessages(12);

      final result = await compressor.compressIfNeeded(
        messages: messages,
        maxTokens: summaryMaxTokens,
        systemPromptTokens: 0,
        personaId: null,
      );

      final summary = result.firstWhere((m) => m.role == AssistantMessageRole.system);
      expect(summary.id, 'system_summary',
          reason: 'personaId 为空应回退到未定域 id');
    });
  });
}
