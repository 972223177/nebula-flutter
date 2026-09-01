import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart'
    show AssistantPersona;
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_entry_provider.dart'
    show aiAssistantEntryPreviewProvider;
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show currentPersonaProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_entry_item.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

/// 以 [RoutePaths.aiAssistant] / [RoutePaths.modelSetup] 为路由渲染入口条目，
/// 供点击导航断言。
GoRouter _router() => GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: AiAssistantEntryItem()),
        ),
        GoRoute(
          path: RoutePaths.aiAssistant,
          builder: (_, _) => const Scaffold(body: Text('AI 助手对话')),
        ),
        GoRoute(
          path: RoutePaths.modelSetup,
          builder: (_, _) => const Scaffold(body: Text('模型设置页')),
        ),
      ],
    );

/// 可控的 [ModelProvider]：[build] 直接暴露已注入的 [ids]，
/// [refreshDownloadedIds] 写回相同 [ids]（带异步耗时），使点击时的导航判断与
/// 等待 UI 完全确定，不依赖真实目录扫描。
class _FakeModelProvider extends ModelProvider {
  _FakeModelProvider(this.ids);
  final List<String> ids;

  @override
  ModelProviderState build() => ModelProviderReady(
        aiEnabled: true,
        defaultModelId: null,
        downloadedIds: ids,
      );

  @override
  Future<void> refreshDownloadedIds({int? generation}) async {
    // 模拟真实目录扫描的异步耗时，使点击时的等待 UI（进度环）在测试窗口内可见。
    await Future<void>.delayed(const Duration(milliseconds: 30));
    state = ModelProviderReady(
      aiEnabled: true,
      defaultModelId: null,
      downloadedIds: ids,
    );
  }
}

void main() {
  testWidgets('点击 有模型 应 显示等待 UI 并最终跳转 AI 助手对话', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(['qwen3']),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark,
          routerConfig: _router(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AiAssistantEntryItem), findsOneWidget);
    await tester.tap(find.byType(AiAssistantEntryItem));
    // 首帧应进入加载态（进度环），明确告知用户正在准备。
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();
    // 准备完成 → 跳转 AI 助手对话，且不应进入模型设置页。
    expect(find.text('AI 助手对话'), findsOneWidget);
    expect(find.text('模型设置页'), findsNothing);
  });

  testWidgets('点击 无模型 应 显示等待 UI 并最终跳转模型设置页', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(const []),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark,
          routerConfig: _router(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AiAssistantEntryItem));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();
    // 不可用（无模型）→ 引导去模型设置页下载。
    expect(find.text('模型设置页'), findsOneWidget);
    expect(find.text('AI 助手对话'), findsNothing);
  });

  testWidgets('即便 build 已有模型数据 点击 仍 先展示等待 UI 再导航',
      (tester) async {
    // 验证点击路径始终显式 await 刷新（不依赖 build 时已有数据而跳过等待）。
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(['qwen3']),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark,
          routerConfig: _router(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AiAssistantEntryItem));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('AI 助手对话'), findsOneWidget);
  });

  testWidgets('tile 头像展示当前人格 emoji，副标题显示消息预览（非人格名）', (
    tester,
  ) async {
    const persona = AssistantPersona(
      id: 'builtin_energetic',
      userId: '0',
      name: '元气',
      avatarEmoji: '💫',
      isBuiltin: true,
      createdAt: 0,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(['qwen3']),
          ),
          currentPersonaProvider.overrideWith((ref) async => persona),
          // subtitle 消息概要位：默认会话最近消息预览
          aiAssistantEntryPreviewProvider.overrideWith(
            (ref) => Stream.value('最近一条 AI 消息预览'),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark,
          routerConfig: _router(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 头像显示人格 emoji；副标题显示消息预览，而非人格名「元气」。
    expect(find.text('💫'), findsOneWidget);
    expect(find.text('最近一条 AI 消息预览'), findsOneWidget);
    expect(find.text('元气'), findsNothing);
  });

  testWidgets('人格 avatarEmoji 为空 应 兜底显示 🤖（回归：空头像）', (tester) async {
    // 存量脏数据：早期播种/旧自定义角色可能 avatarEmoji=''，tile 头像不得为空。
    const persona = AssistantPersona(
      id: 'builtin_default',
      userId: '0',
      name: '默认',
      avatarEmoji: '',
      isBuiltin: true,
      createdAt: 0,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(['qwen3']),
          ),
          currentPersonaProvider.overrideWith((ref) async => persona),
          // 无消息时 subtitle 显示引导文案（不再显示人格名「默认」）。
          aiAssistantEntryPreviewProvider.overrideWith(
            (ref) => Stream.value(null),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.dark,
          routerConfig: _router(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 头像兜底 🤖（而非空）；subtitle 为引导文案，而非人格名「默认」。
    expect(find.text('🤖'), findsOneWidget);
    expect(find.text('开始和 Nebula 助手聊天'), findsOneWidget);
    expect(find.text('默认'), findsNothing);
  });
}
