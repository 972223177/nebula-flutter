import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/widgets/nebula_segmented.dart';

/// 默认模型选择策略 UI 段（CLOUD-06 / D-12 顶部）。
///
/// **命名注意**：本类名 `DefaultModelSelectorView`（文件
/// `default_model_selector_view.dart`），规避与 core 层 `DefaultModelSelector`
/// 类（08-03）的命名冲突。
///
/// 三策略选择用 [NebulaSegmented]（**禁用 `Radio(groupValue)`**，见禁用清单），
/// 选择经 core 层 [DefaultModelSelectorNotifier] 持久化到 SharedPreferences。
class DefaultModelSelectorView extends ConsumerWidget {
  const DefaultModelSelectorView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selector = ref.watch(defaultModelSelectorProvider);
    final bg = sectionBg(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Text('默认模型策略', style: Theme.of(context).textTheme.titleSmall),
          ),
          Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: NebulaSegmented<ModelSelectionMode>(
              tabs: const [
                (value: ModelSelectionMode.localOnly, label: '本地', enabled: true),
                (
                  value: ModelSelectionMode.specificCloud,
                  label: '云端',
                  enabled: true,
                ),
                (
                  value: ModelSelectionMode.adaptive,
                  label: '自适应',
                  enabled: true,
                ),
              ],
              selected: selector.mode,
              onChanged: (mode) =>
                  ref.read(defaultModelSelectorProvider.notifier).setMode(mode),
            ),
          ),
        ],
      ),
    );
  }
}
