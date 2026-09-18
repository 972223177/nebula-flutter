import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart'
    show AssistantPersona;
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart'
    show aiAssistantNotifierProvider;
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show assistantSessionRepoProvider, currentPersonaProvider, personaListProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/character_create_page.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/character_picker.dart';

/// 切换人格：写 SP 持久化当前人格 id，并失效 [currentPersonaProvider]。
/// 与 local 模型加载无关——切换人格不触发模型重载。
///
/// **不 invalidate [aiAssistantNotifierProvider]**：AI 助手已是常驻底部 tab，
/// notifier 常驻存活——`AIAssistantNotifier` 内部 `ref.listen(
/// currentPersonaProvider)` 会把新人格**就地**写入 state（保留会话与消息，
/// 不重跑 build、不重载历史）。若 notifier 尚未创建（如从会话列表入口进入
/// 面板），下次 build 从 SP 读取最新人格，行为与旧实现一致。
///
/// 中心圆钮长按 / AI 页 AppBar 人格按钮共用本入口。
Future<void> switchPersona(WidgetRef ref, String personaId) async {
  final prefs = ref.read(sharedPreferencesProvider);
  await prefs.setString('ai_assistant_current_persona', personaId);
  ref.invalidate(currentPersonaProvider);
}

/// 角色选择面板（选择 + 创建 + 编辑 + 删除）。
///
/// 两个入口共用：底部导航中心圆钮长按（`AiAssistantCenterTabButton`）与
/// AI 页 AppBar 人格按钮（`AiAssistantPersonaAction`）。
///
/// 与旧页面内 [_showCharacterPicker] 等价，但切人格改为 [switchPersona]
/// （写 SP + invalidate，不依赖 notifier），从根上避免「切人格时 notifier 已
/// dispose 却仍用旧 ref」的 provider disposed 报错。
///
/// **pop 归属铁律**：[NebulaSheet] 系入口以 `useRootNavigator: true` 挂在根
/// navigator 上；关闭面板必须用**面板内部 context**（下方 [Builder] 捕获的
/// `sheetCtx`，位于面板路由子树）。严禁用调用方传入的 [context]（位于
/// GoRouter 嵌套 navigator）pop——那会弹掉 tab 根页面，触发
/// `GoRouterDelegate currentConfiguration.isNotEmpty` 断言崩溃。
Future<void> showCharacterPickerSheet(BuildContext context, WidgetRef ref) {
  void refresh() {
    ref.invalidate(personaListProvider);
    ref.invalidate(currentPersonaProvider);
  }

  return NebulaSheet.draggableHalfPanel<void>(
    context: context,
    title: '选择角色',
    isDismissible: true,
    bottom: Builder(
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xxl,
          AppSpacing.sm,
          AppSpacing.xxl,
          AppSpacing.sm,
        ),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.tonal(
            onPressed: () async {
              Navigator.of(sheetCtx).pop();
              final created = await Navigator.of(context).push<AssistantPersona>(
                MaterialPageRoute(
                  builder: (_) => const CharacterCreatePage(),
                ),
              );
              if (created != null && context.mounted) {
                await switchPersona(ref, created.id);
                refresh();
              }
            },
            child: const Text('＋ 自定义角色'),
          ),
        ),
      ),
    ),
    // 内容改为 watch（而非打开瞬间的 read 快照）：首次打开 provider 尚在加载
    // 时展示 loading，就绪后自动填入列表；编辑/删除后经 refresh() 失效亦能
    // 实时反映，不依赖关闭重开。
    child: Consumer(
      builder: (sheetCtx, sheetRef, _) {
        final personasAsync = sheetRef.watch(personaListProvider);
        final currentId = sheetRef.watch(currentPersonaProvider).value?.id;
        final characters = personasAsync.value ?? const <AssistantPersona>[];

        if (characters.isEmpty) {
          return personasAsync.isLoading
              ? const Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                )
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      '暂无角色',
                      style: Theme.of(sheetCtx).textTheme.bodyMedium,
                    ),
                  ),
                );
        }

        return CharacterPicker(
          characters: characters,
          currentId: currentId,
          // CharacterPicker 内部已用面板自身 context pop 关闭面板，此处严禁再
          // pop（否则弹掉 GoRouter 嵌套 navigator 的 tab 根页面，见类注释）。
          onSelect: (persona) {
            switchPersona(ref, persona.id);
          },
          onEditTap: (persona) async {
            Navigator.of(sheetCtx).pop();
            final updated = await Navigator.of(context).push<AssistantPersona>(
              MaterialPageRoute(
                builder: (_) => CharacterCreatePage(editPersona: persona),
              ),
            );
            if (updated != null && context.mounted) {
              if (ref.read(currentPersonaProvider).value?.id == persona.id) {
                await switchPersona(ref, updated.id);
              }
              refresh();
            }
          },
          onDeleteTap: (persona) async {
            Navigator.of(sheetCtx).pop();
            if (!context.mounted) return;
            if (persona.isBuiltin) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('内置角色不可删除')),
              );
              return;
            }
            final confirmed = await NebulaDialog.destructive(
              context,
              title: '删除角色',
              message: '确定删除角色「${persona.name}」吗？此操作不可撤销。',
              confirmText: '删除',
            );
            if (confirmed != true || !context.mounted) return;
            // repo 懒读：仅删除流程需要（打开面板即 read 会无谓构建 DB 绑定）。
            final repo = ref.read(assistantSessionRepoProvider);
            await repo.deletePersona(persona.id);
            if (!context.mounted) return;
            if (ref.read(currentPersonaProvider).value?.id == persona.id) {
              // WR-04：删除当前人格后，回退目标须从「删除后剩余列表」取，
              // 杜绝回退到已删除对象导致 UI 悬空。
              final remaining = await repo.loadPersonas();
              if (remaining.isNotEmpty) {
                final fallback = remaining.firstWhere(
                  (p) => p.isBuiltin,
                  orElse: () => remaining.first,
                );
                await switchPersona(ref, fallback.id);
              }
            }
            refresh();
          },
        );
      },
    ),
  );
}
