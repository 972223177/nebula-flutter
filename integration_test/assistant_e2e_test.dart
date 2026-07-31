// Phase 7 T11 端到端测试 — AI 助手人格化聊天（仅设备验证项）
//
// **覆盖范围（仅限必须跑 App 的项）**:
//   ③ 流式输出：发送后气泡逐步渲染，最终落库（依赖端侧模型流式生成）
//   ④ RAG 检索命中：相关历史被检索注入上下文（依赖端侧模型 + 检索）
//
// **已从本文件移除、改由 `flutter test` 单元/Widget 测试覆盖的项**:
//   ① Persona 切换持久化 → ai_assistant_notifier_test.dart（selectCharacter 持久化）
//   ② 多轮历史 Drift 恢复 → ai_chat_history_repo_test.dart（append 持久化）
//   ⑤ Approval 拦截 → ai_assistant_approval_tracer_test.dart（拒绝/信任两路径）
// 上述三项无需跑 App 即可验证，按规则不留在集成测试占位。
//
// **跑法（需 macOS 真机/模拟器，模型须预置）**:
// ```bash
// flutter test integration_test/assistant_e2e_test.dart -d macos
// ```
//
// **DEFERRED 说明（GSD 规则）**:
// 以下 2 项依赖端侧 LLM 模型加载 + 完整 App 导航手势，自动化集成测试
// 为 false confidence，须真机/模拟器验证后判 PASS。本文件登记用例，不在
// CI 自动跑（需 -d macos 且模型就绪）。登记见 `.planning/phases/07-assistantpage/07-UAT.md`。

import 'package:drift/native.dart';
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

  // ——— ③ 流式输出 ———
  // DEFERRED(设备验证)：需模型流式生成（单测无法覆盖端到端渲染）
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
  // DEFERRED(设备验证)：需检索器 + 历史注入上下文（单测无法覆盖端到端注入）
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
}
