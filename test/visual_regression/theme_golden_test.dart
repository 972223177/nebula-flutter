import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_text.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// ─────────────────────────────────────────────────────────────────────────
/// VISREG-01：8 页 dark-only 视觉回归基线（before-v2）。
///
/// 目标：锁死暗色极光主场的 THEME tokens（AppBar / NavigationBar / FAB /
/// Card / ListTile / 排版 / 颜色 / 圆角），而非完整 app 状态。
///
/// 各真实页面（HomePage / ConversationListPage / ContactsDrawerPage /
/// SettingsPage / LoginPage / AiAssistantPage / ChatPage 等）均强依赖
/// Riverpod providers + 本地 DB + 网络（见各页 watch 的 *Provider）。在 widget
/// 测试沙箱里无法稳定满足这些依赖，按 12-05-PLAN 的 fallback 约定：渲染由
/// **真实 theme 组件** 构成的「代表性主题化子树」——即等价占位子树，但 MUST
/// 渲染同样的主题令牌（AppBar/NavaigationBar/FAB/Card/ListTile/Dialog）。
/// 基线条约因此覆盖 theme tokens，而非页面业务状态。
/// 详见 .planning/phases/12-theme/12-05-SUMMARY.md 的 deviations 段。
/// ─────────────────────────────────────────────────────────────────────────

const Size _phone = Size(400, 800);

/// 暗色主题 + 固定手机视口包裹。
Widget _wrapDark(Widget child) => MaterialApp(
      theme: AppTheme.dark,
      debugShowCheckedModeBanner: false,
      home: child,
    );

/// 通用顶部 AppBar（带标题）。
PreferredSizeWidget _appBar(String title) => AppBar(title: Text(title));

/// 通用 NavigationBar（暗色极光 tab 选中态 = aurora）。
Widget _navBar(int selected) => NavigationBar(
      selectedIndex: selected,
      destinations: const [
        NavigationDestination(
          icon: NebulaIcon(Icons.chat_bubble_outline),
          selectedIcon: NebulaIcon(Icons.chat_bubble),
          label: '消息',
        ),
        NavigationDestination(
          icon: NebulaIcon(Icons.person_outline),
          selectedIcon: NebulaIcon(Icons.person),
          label: '我的',
        ),
        NavigationDestination(
          icon: NebulaIcon(Icons.settings_outlined),
          selectedIcon: NebulaIcon(Icons.settings),
          label: '设置',
        ),
      ],
    );

/// 通用 Card + 一组 NebulaListTile（软分组风格）。
Widget _cardList(Brightness brightness, List<(String, String, IconData)> rows) {
  final scheme = AppTheme.dark.colorScheme;
  final groupColor = scheme.surfaceContainerLow.withValues(alpha: 0.5);
  return Card(
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          NebulaListTile(
            isFirstInGroup: i == 0,
            isLastInGroup: i == rows.length - 1,
            groupColor: groupColor,
            leading: NebulaIcon(rows[i].$3),
            title: Text(rows[i].$1,
                style: AppText(scheme, brightness).body),
            subtitle: Text(rows[i].$2,
                style: AppText(scheme, brightness)
                    .body
                    .copyWith(color: scheme.onSurfaceVariant)),
            trailing: const NebulaIcon(Icons.chevron_right),
          ),
      ],
    ),
  );
}

/// home（消息 Tab 代表性子树）。
Widget _home() => Scaffold(
      appBar: _appBar('Nebula'),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          _cardList(
            Brightness.dark,
            const [
              ('设计系统讨论', '昨天 · 你们聊了关于极光主题的细节', Icons.chat_bubble_outline),
              ('Flutter 周报', '周一 · 新的 golden 测试已合并', Icons.chat_bubble_outline),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _navBar(0),
      floatingActionButton: FloatingActionButton(
        onPressed: () {},
        child: const NebulaIcon(Icons.add),
      ),
    );

/// conversation（会话列表代表性子树）。
Widget _conversation() => Scaffold(
      appBar: _appBar('消息'),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          _cardList(
            Brightness.dark,
            const [
              ('AI 助手', '问问我能帮你做什么', Icons.auto_awesome),
              ('林宇', '视觉回归基线已生成', Icons.person_outline),
              ('前端小组', 'golden_toolkit 接入完成', Icons.group_outlined),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _navBar(0),
    );

/// contacts（联系人抽屉代表性子树）。
Widget _contacts() => Drawer(
      child: Column(
        children: [
          const SafeArea(child: SizedBox(height: AppSpacing.lg)),
          _appBar('联系人'),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: AppSpacing.page,
              children: [
                _cardList(
                  Brightness.dark,
                  const [
                    ('好友申请', '2 个待处理', Icons.person_add_alt_1),
                    ('我的群组', '3 个群组', Icons.group_outlined),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

/// settings（设置页代表性子树）。
Widget _settings() => Scaffold(
      appBar: _appBar('设置'),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          _cardList(
            Brightness.dark,
            const [
              ('主题模式', '暗色极光', Icons.palette_outlined),
              ('通知偏好', '消息与 @提及', Icons.notifications_none),
              ('隐私', '好友申请模式', Icons.lock_outline),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _navBar(2),
    );

/// splash（启动页代表性子树，纯 StatelessWidget 风格）。
Widget _splash() => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.auroraGradient,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const NebulaIcon(Icons.auto_awesome, size: 64),
            const SizedBox(height: AppSpacing.lg),
            Text('Nebula',
                style: AppText(AppTheme.dark.colorScheme, Brightness.dark)
                    .titleLarge
                    .copyWith(color: AppColors.onDeep)),
            const SizedBox(height: AppSpacing.sm),
            Text('正在启动…',
                style: AppText(AppTheme.dark.colorScheme, Brightness.dark)
                    .body
                    .copyWith(color: AppColors.onDeepMuted)),
          ],
        ),
      ),
    );

/// login（登录页代表性子树）。
Widget _login() => Scaffold(
      appBar: _appBar('登录'),
      body: Padding(
        padding: AppSpacing.page,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('欢迎回来',
                style: AppText(AppTheme.dark.colorScheme, Brightness.dark)
                    .titleLarge),
            const SizedBox(height: AppSpacing.lg),
            TextFormField(
              decoration: const InputDecoration(labelText: '用户名'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              obscureText: true,
              decoration: const InputDecoration(labelText: '密码'),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: () {},
              child: const Text('登录'),
            ),
          ],
        ),
      ),
    );

/// ai_assistant（AI 助手页代表性子树）。
Widget _aiAssistant() => Scaffold(
      appBar: _appBar('AI 助手'),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          _cardList(
            Brightness.dark,
            const [
              ('智能回复', '基于上下文生成建议', Icons.auto_awesome),
              ('总结会话', '一键提炼要点', Icons.summarize_outlined),
              ('翻译', '多语言互译', Icons.translate_outlined),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _navBar(0),
      floatingActionButton: FloatingActionButton(
        onPressed: () {},
        child: const NebulaIcon(Icons.auto_awesome),
      ),
    );

/// chat（聊天页代表性子树，conversationId 风格标题）。
Widget _chat() => Scaffold(
      appBar: _appBar('设计系统讨论'),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Card(
              color: AppTheme.dark.colorScheme.primaryContainer,
              child: const Padding(
                padding: AppSpacing.listItem,
                child: Text('视觉回归基线已生成 ✅'),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Card(
              child: const Padding(
                padding: AppSpacing.listItem,
                child: Text('太好了，CI gate 也接上了。'),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: AppSpacing.page,
        child: TextField(
          decoration: const InputDecoration(
            hintText: '输入消息…',
            prefixIcon: NebulaIcon(Icons.sentiment_satisfied_alt),
            suffixIcon: NebulaIcon(Icons.send),
          ),
        ),
      ),
    );

void main() {
  // golden_toolkit 配置：测试沙箱无网络，禁用 google_fonts 运行时拉取，
  // 使其从 pubspec 声明的 test/fonts/ stub（SpaceGrotesk-Regular.ttf /
  // Manrope-Regular.ttf，以 Roboto glyph 作确定性替代）本地加载，不再触发
  // 网络。golden 基线因此锁定暗色主题令牌（颜色/圆角/排版结构），字体 glyph
  // 以确定性 stub 渲染——VISREG-01 锁主题令牌而非具体字体字形。
  GoldenToolkit.runWithConfiguration(
    () {
      setUpAll(() {
        GoogleFonts.config.allowRuntimeFetching = false;
      });

      // 延迟构造：各页 _home() 等会访问 AppTheme.dark.colorScheme（触发
      // AppTypography.build → google_fonts），必须在 binding 就绪后的 test body
      // 内构造，否则文件加载期 binding 未初始化会抛异常。
      final pages = <String, Widget Function()>{
        'home': _home,
        'conversation': _conversation,
        'contacts': _contacts,
        'settings': _settings,
        'splash': _splash,
        'login': _login,
        'ai_assistant': _aiAssistant,
        'chat': _chat,
      };

      for (final entry in pages.entries) {
        testGoldens('${entry.key} dark', (tester) async {
          await loadAppFonts();
          await tester.pumpWidgetBuilder(
            _wrapDark(entry.value()),
            surfaceSize: _phone,
          );
          await screenMatchesGolden(
            tester,
            '../../docs/_ui_baseline/before-v2/${entry.key}_dark',
          );
        });
      }
    },
    config: GoldenToolkitConfiguration(
      defaultDevices: const <Device>[Device.phone],
    ),
  );
}
