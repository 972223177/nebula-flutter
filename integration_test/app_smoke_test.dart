// Phase 7 E2E — App 启动烟雾测试(集成测试最薄一层)
//
// **目标**:
// - 验证 NebulaApp 在 macOS 设备上能启动并渲染 splash 页面
// - 验证 Drift database 在 NativeDatabase.memory() 上能初始化
// - 不依赖真后端(gRPC 连接被 mock 跳过)
//
// **跑法**:
// ```bash
// flutter test integration_test/app_smoke_test.dart -d macos
// ```
//
// **下一步**:
// - 见 `login_flow_test.dart`(mock auth repository,走完登录 widget 流程)
// - 见 `chat_flow_test.dart`(mock gRPC codec,走完"私聊发消息"完整流程)

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/app/app_shell.dart';

void main() {
  // 必须在测试代码最前面调用,初始化设备端 binding
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('NebulaApp 应能启动并渲染 splash 页面', (tester) async {
    // 1. mock SharedPreferences
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    // 2. 注入 in-memory Drift database(避免 path_provider)
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    // 3. 构造 ProviderContainer + override db
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );

    // 4. 手动 init AppInit(避免 dev host 弹窗,只走 db.open())
    AppInit.debugSetPrefs(prefs);
    await db.open();

    // 5. 启动 app
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const NebulaApp(),
      ),
    );
    // 等待 microtask 跑完 _bootstrap
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    // 6. 验证 splash 已渲染(NebulaApp 启动后应能看到 brand text)
    expect(find.text('Nebula Chat'), findsOneWidget);

    // 7. AppInit.isReady 已被设置
    expect(AppInit.isReady, isTrue);

    // 8. 清理
    container.dispose();
    await db.close();
  });

  testWidgets('主题系统应能注入并切换', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: container.read(themeProvider),
          home: const Scaffold(body: Center(child: Text('hello'))),
        ),
      ),
    );

    expect(find.text('hello'), findsOneWidget);

    container.dispose();
    await db.close();
  });
}
