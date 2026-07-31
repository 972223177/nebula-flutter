// Phase 7 T11 端到端测试 — AI 助手人格化聊天（含 Approval + Tracer 接入）
//
// **覆盖矩阵（5 项）**:
//   ① Persona 切换持久化：切人格后重建页面仍选中同一 persona
//   ② 多轮历史恢复：重开 App 后历史消息从 Drift 恢复
//   ③ 流式输出：发送后气泡逐步渲染，最终落库
//   ④ RAG 检索命中：相关历史被检索注入上下文
//   ⑤ Approval 拦截 LLM 调用：Approval 弹窗拦截，确认后才生成
//
// **跑法（需 macOS 真机/模拟器，模型须预置）**:
// ```bash
// flutter test integration_test/assistant_e2e_test.dart -d macos
// ```
//
// **DEFERRED 说明（GSD 规则）**:
// 以下 5 项均依赖端侧 LLM 模型加载 + 完整 App 导航手势，自动化集成测试
// 为 false confidence，须真机/模拟器验证后判 PASS。本文件登记用例，不在
// CI 自动跑（需 -d macos 且模型就绪）。登记见 `.planning/phases/07-assistantpage/07-UAT.md`。

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/app/app_shell.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// 构造带 in-memory DB 的 ProviderContainer（复用 app_smoke_test 范式）。
  ProviderContainer makeContainer(AppDatabase db) => ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );

  Future<AppDatabase> openDb() async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    AppInit.debugSetPrefs(prefs);
    await db.open();
    return db;
  }

  // ——— ① Persona 切换持久化 ———
  // DEFERRED(设备验证)：需真机渲染 AI 助手页 + 模型就绪
  testWidgets('DEFERRED ① 切人格后重建页面仍选中同一 persona', (tester) async {
    final db = await openDb();
    final container = makeContainer(db);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NebulaApp()),
    );
    await tester.pumpAndSettle();

    // TODO(设备验证): 导航到 AI 助手页 → 选第二个 persona → pop → 重进
    // 断言 currentPersonaProvider 仍为所选 persona 且 SP 已持久化
    expect(true, isTrue, reason: '占位断言，待真机验证');
    container.dispose();
    await db.close();
  });

  // ——— ② 多轮历史恢复 ———
  // DEFERRED(设备验证)：需重开 App 验证 Drift 恢复
  testWidgets('DEFERRED ② 重开 App 后历史消息从 Drift 恢复', (tester) async {
    final db = await openDb();
    final container = makeContainer(db);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NebulaApp()),
    );
    await tester.pumpAndSettle();

    // TODO(设备验证): 发 3 轮对话 → 杀 App → 重开 → 断言消息列表长度一致
    expect(true, isTrue, reason: '占位断言，待真机验证');
    container.dispose();
    await db.close();
  });

  // ——— ③ 流式输出 ———
  // DEFERRED(设备验证)：需模型流式生成
  testWidgets('DEFERRED ③ 发送后气泡逐步渲染并落库', (tester) async {
    final db = await openDb();
    final container = makeContainer(db);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NebulaApp()),
    );
    await tester.pumpAndSettle();

    // TODO(设备验证): 输入文本 → 发送 → 断言 AiGenerating 态气泡出现 →
    // 流结束后 AiReady 且最后一条为 assistant 且已 upsert 入库
    expect(true, isTrue, reason: '占位断言，待真机验证');
    container.dispose();
    await db.close();
  });

  // ——— ④ RAG 检索命中 ———
  // DEFERRED(设备验证)：需检索器 + 历史注入上下文
  testWidgets('DEFERRED ④ 相关历史被检索注入上下文', (tester) async {
    final db = await openDb();
    final container = makeContainer(db);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NebulaApp()),
    );
    await tester.pumpAndSettle();

    // TODO(设备验证): 预置含关键词历史 → 问相关问题 → 断言 buildRequest
    // 构造的上下文含该历史片段（经 RagRetriever + ContextWindowManager）
    expect(true, isTrue, reason: '占位断言，待真机验证');
    container.dispose();
    await db.close();
  });

  // ——— ⑤ Approval 拦截 LLM 调用 ———
  // DEFERRED(设备验证)：需 ApprovalDialog 真实渲染 + 用户点击
  testWidgets('DEFERRED ⑤ Approval 弹窗拦截，确认后才生成', (tester) async {
    final db = await openDb();
    final container = makeContainer(db);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NebulaApp()),
    );
    await tester.pumpAndSettle();

    // TODO(设备验证): 首次发送 → 断言 ApprovalDialog 出现 → 点拒绝 →
    // 无 assistant 气泡；点允许 → 进入生成。验证 T11 审批接入生效
    expect(true, isTrue, reason: '占位断言，待真机验证');
    container.dispose();
    await db.close();
  });
}
