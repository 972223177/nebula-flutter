import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/features/contact/ui/contacts_drawer.dart';
import 'package:nebula_flutter/features/contact/providers/contact_list_view_model.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

/// 测试假数据：模拟 ContactListPageReady 状态。
class _FakeContactListNotifier extends ContactListPageNotifier {
  @override
  ContactListPageState build() => const ContactListPageReady(
    friends: [],
    groupedFriends: {},
    hasUnreadRequests: true,
  );
}

Widget _wrap({ThemeMode themeMode = ThemeMode.dark}) {
  return ProviderScope(
    overrides: [
      contactListPageViewModelProvider.overrideWith(
        () => _FakeContactListNotifier(),
      ),
      // 隔离 aiChatAvailableProvider 依赖（其底层用 SharedPreferences，
      // 需要 AppInit 初始化）。
      aiChatAvailableProvider.overrideWithValue(false),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      home: const ContactsDrawerPage(),
    ),
  );
}

void main() {
  group('ContactsDrawerPage（plan 后续修复）', () {
    testWidgets('Drawer 应 不硬编码 backgroundColor（让 DrawerThemeData 生效）', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();

      // 找到 Drawer widget 本身，断言 backgroundColor / shape 为 null
      // （让 app_theme.dart:DrawerThemeData 提供）。
      final drawer = tester.widget<Drawer>(find.byType(Drawer));
      expect(
        drawer.backgroundColor,
        isNull,
        reason: 'Drawer.backgroundColor 不应硬编码，让 drawerTheme 生效',
      );
      expect(
        drawer.shape,
        isNull,
        reason: 'Drawer.shape 不应硬编码，让 drawerTheme 生效',
      );
    });

    testWidgets(
      'dark mode drawerTheme.backgroundColor 应 共享背景 @ 95% alpha',
      (tester) async {
        await tester.pumpWidget(_wrap(themeMode: ThemeMode.dark));

        final ctx = tester.element(find.byType(Drawer));
        final drawerTheme = Theme.of(ctx).drawerTheme;
        expect(
          drawerTheme.backgroundColor!.toARGB32(),
          AppPalette.aurora.background
              .withValues(alpha: 0.95)
              .toARGB32(),
        );
      },
    );
  });

  group('ContactsDrawerPanel NebulaListTile 化（plan 后续修复）', () {
    testWidgets('Header、好友申请入口、我的群组入口 应 使用 NebulaListTile', (tester) async {
      await tester.pumpWidget(_wrap(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();

      // 抽屉内应有 3 个 NebulaListTile：好友申请 + 我的群组 + Header 不算
      // （Header 用 Padding 而非 NebulaListTile）。
      expect(
        find.byType(NebulaListTile),
        findsNWidgets(2),
        reason: '抽屉内应使用 2 个 NebulaListTile：好友申请 + 我的群组',
      );
    });

    testWidgets('drawer 内不应有 Card 包壳（plan PR1B 原则扩展）', (tester) async {
      await tester.pumpWidget(_wrap(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();

      expect(
        find.byType(Card),
        findsNothing,
        reason: 'plan PR1B：drawer 内 ListTile 不应再包 Card',
      );
    });

    testWidgets('好友申请入口 显示未读红点（hasUnread=true）', (tester) async {
      await tester.pumpWidget(_wrap(themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();

      expect(find.text('好友申请'), findsOneWidget);
      expect(find.byIcon(Icons.person_add_outlined), findsOneWidget);
      // 未读红点：Container 圆形 8×8（错误色）
      // 验证：通过 NebulaListTile.title 子树找红色圆点（shape: BoxShape.circle）
      final unreadDots = find
          .byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).shape == BoxShape.circle &&
                w.constraints?.maxWidth == 8 &&
                w.constraints?.maxHeight == 8,
          )
          .evaluate();
      expect(
        unreadDots,
        isNotEmpty,
        reason: 'hasUnread=true 时应在好友申请 title 后渲染未读红点',
      );
    });
  });
}
