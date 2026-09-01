/// showCharacterPickerSheet（角色选择面板）widget 测试。
///
/// 回归覆盖（2026-09-01 会话列表 tile 迁移引入的两个 bug）：
/// 1. **首次打开为空**：内容原为打开瞬间的 `ref.read` 快照，首次打开时
///    `personaListProvider` 尚在加载 → 列表为空且不更新。现改为面板内
///    `Consumer` watch → loading 占位 + 就绪后自动渲染。
/// 2. **选择角色弹掉宿主页**：原 onSelect 回调用调用方 context（GoRouter
///    嵌套 navigator）二次 pop → 弹掉 tab 根页面，触发
///    `GoRouterDelegate currentConfiguration.isNotEmpty` 断言。现 pop 只由
///    面板自身 context（root navigator）承担。测试用内嵌 Navigator 模拟
///    嵌套结构，断言「面板关闭但宿主页保留」。
///
/// 注意：loading 占位为无限旋转 spinner，相关断言一律用固定帧 `pump()`，
/// 禁止 `pumpAndSettle`（动画永不结束必超时）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show currentPersonaProvider, personaListProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/character_picker_sheet.dart';

const _builtin = AssistantPersona(
  id: 'builtin_default',
  userId: '0',
  name: '默认',
  description: '友好、乐于助人的聊天伙伴',
  avatarEmoji: '🤖',
  isBuiltin: true,
  createdAt: 0,
);

const _custom = AssistantPersona(
  id: 'custom_1',
  userId: 'u',
  name: '我的角色',
  description: '自定义',
  avatarEmoji: '✨',
  createdAt: 1,
);

/// 宿主页哨兵（位于内嵌 Navigator —— 模拟 GoRouter tab 根页面）。
const _sentinelKey = Key('sentinel_tab_root');

/// 内嵌 Navigator 的宿主页：哨兵 + 打开面板入口按钮，模拟 tile 所在页。
/// 入口按钮 context 解析到 inner navigator（面板经 useRootNavigator 挂
/// root），与 GoRouter StatefulShellRoute 下 tile 的真实结构同构。
class _HostPage extends StatelessWidget {
  const _HostPage();

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('宿主页', key: _sentinelKey),
              TextButton(
                onPressed: () => showCharacterPickerSheet(context, ref),
                child: const Text('打开面板'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<SharedPreferences> _pumpHost(
  WidgetTester tester, {
  required Future<List<AssistantPersona>> Function() personasBuilder,
}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        personaListProvider.overrideWith((ref) => personasBuilder()),
        currentPersonaProvider.overrideWith(
          (ref) async => (await personasBuilder()).first,
        ),
      ],
      child: const MaterialApp(
        home: Navigator(
          onDidRemovePage: _onDidRemovePage,
          pages: [MaterialPage(child: _HostPage())],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return sp;
}

void _onDidRemovePage(Page<Object?> page) {}

/// 打开面板。loading 占位含无限动画，只做固定帧 pump，不 pumpAndSettle。
Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.text('打开面板'));
  await tester.pump(); // showModalBottomSheet 入帧
  await tester.pump(const Duration(milliseconds: 400)); // 入场动画完成
}

void main() {
  testWidgets('首次打开应显示 loading，数据就绪后自动渲染角色列表（回归：首次为空）',
      (tester) async {
    final completer = Completer<List<AssistantPersona>>();
    await _pumpHost(tester, personasBuilder: () => completer.future);

    await _openSheet(tester);
    // provider 未就绪：面板标题在、角色列表未渲染（loading 占位）。
    expect(find.text('选择角色'), findsOneWidget);
    expect(find.text('默认'), findsNothing);

    // 数据就绪 → 面板自动填充列表（无需关闭重开）。
    completer.complete(const [_builtin, _custom]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('我的角色'), findsOneWidget);
    expect(find.text('＋ 自定义角色'), findsOneWidget);
  });

  testWidgets('选择角色应仅关闭面板且保留宿主页（回归：弹掉嵌套 navigator 根页）',
      (tester) async {
    final prefs = await _pumpHost(
      tester,
      personasBuilder: () async => const [_builtin, _custom],
    );

    await _openSheet(tester);
    await tester.tap(find.text('我的角色'));
    await tester.pumpAndSettle(); // 关闭动画（此时无无限动画，可 settle）

    // 面板已关闭。
    expect(find.text('选择角色'), findsNothing);
    // ★ 宿主页仍在（旧实现会经调用方 context 把 inner navigator 弹空，
    //   GoRouter 下触发 currentConfiguration.isNotEmpty 断言崩溃）。
    expect(find.byKey(_sentinelKey), findsOneWidget);
    // 人格已切换持久化。
    expect(prefs.getString('ai_assistant_current_persona'), 'custom_1');
  });
}
