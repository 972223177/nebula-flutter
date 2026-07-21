import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/aurora_colors.dart';
import '../../../core/widgets/nebula_app_bar.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../data/models/character_role.dart';
import '../providers/character_role_provider.dart';

/// 自定义角色创建/编辑页。
class CharacterCreatePage extends ConsumerStatefulWidget {
  final CharacterRole? editRole; // null = 创建模式

  const CharacterCreatePage({super.key, this.editRole});

  @override
  ConsumerState<CharacterCreatePage> createState() =>
      _CharacterCreatePageState();
}

class _CharacterCreatePageState extends ConsumerState<CharacterCreatePage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _promptCtrl;
  String _selectedEmoji = '🤖';
  bool _valid = false;
  // 仅在字段被用户触碰过（输入/失焦）后才展示 errorText，避免全新表单一打开就报红。
  bool _nameTouched = false;
  bool _promptTouched = false;

  static const _emojis = [
    '🤖',
    '🥶',
    '📚',
    '💫',
    '😏',
    '🤗',
    '😎',
    '🧐',
    '🥳',
    '😇',
    '🤓',
    '🦊',
    '🐱',
    '🐶',
    '🦄',
    '🐼',
    '🌟',
    '🔥',
    '💡',
    '🎯',
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.editRole?.name ?? '');
    _descCtrl = TextEditingController(text: widget.editRole?.description ?? '');
    _promptCtrl = TextEditingController(
      text: widget.editRole?.systemPrompt ?? '',
    );
    if (widget.editRole != null) {
      _selectedEmoji = widget.editRole!.icon;
    }
    _nameCtrl.addListener(_validate);
    _promptCtrl.addListener(_validate);
    _validate(); // 预填（编辑模式）时立即纠正 _valid，避免保存按钮误禁用
  }

  void _markNameTouched() {
    if (!_nameTouched) setState(() => _nameTouched = true);
  }

  void _markPromptTouched() {
    if (!_promptTouched) setState(() => _promptTouched = true);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _promptCtrl.dispose();
    super.dispose();
  }

  void _validate() {
    final valid =
        _nameCtrl.text.trim().isNotEmpty &&
        _promptCtrl.text.trim().isNotEmpty &&
        _nameCtrl.text.length <= 10 &&
        _promptCtrl.text.length <= 2000;
    if (valid != _valid) setState(() => _valid = valid);
  }

  Future<void> _save() async {
    final role = CharacterRole(
      id: widget.editRole?.id ?? const Uuid().v4(),
      name: _sanitize(_nameCtrl.text.trim()),
      icon: _selectedEmoji,
      description: _sanitize(_descCtrl.text.trim()),
      systemPrompt: _sanitizePrompt(_promptCtrl.text.trim()),
      isBuiltin: false,
    );

    final repo = ref.read(characterRoleRepoProvider);
    final isEdit = widget.editRole != null;

    final bool success;
    if (isEdit) {
      success = await repo.update(role);
    } else {
      // 创建模式必须落库：原实现漏调 addCustom，导致新建角色无法持久化。
      await repo.addCustom(role);
      success = true; // addCustom 仅在 SP 写入失败时无效（不影响 UI）
    }

    if (!mounted) return;

    if (!success) {
      // race 窗口：用户在 createPage 编辑期间，另一个流程（理论）删除了该角色
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('该角色已不存在，无法保存修改'),
          duration: Duration(seconds: 3),
        ),
      );
      // 不 pop — 用户在 prompt 查看错误信息
      return;
    }

    // 返回创建/编辑后的角色，便于调用方（角色选择面板）自动切换。
    Navigator.of(context).pop(role);
  }

  String _sanitize(String text) {
    if (text.length > 10) text = text.substring(0, 10);
    return text;
  }

  String _sanitizePrompt(String prompt) {
    if (prompt.length > 2000) prompt = prompt.substring(0, 2000);
    return prompt
        .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
        .replaceAll(RegExp(r'</\s*\w+\s*>'), '');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 终极扫尾: 与 phase 21 ai_assistant_page 模式一致——暗色下用 seedDeep 主场，
    // light 保持 scheme.surface（M3 规范）。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final isEdit = widget.editRole != null;

    return NebulaScaffold(
      backgroundColor: isDark && auroraColors != null
          ? auroraColors.seedDeep
          : scheme.surface,
      appBar: NebulaAppBar(
        titleText: isEdit ? '编辑角色' : '创建角色',
        actions: [
          TextButton(onPressed: _valid ? _save : null, child: const Text('保存')),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Emoji 选择
            Text('图标', style: Theme.of(context).textTheme.titleSmall),
            AppSpacing.gapSm,
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: _emojis.map((e) {
                final selected = e == _selectedEmoji;
                return GestureDetector(
                  onTap: () => setState(() => _selectedEmoji = e),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      // emoji 选中态全栈级派生：暗色下走 onDeep@0.16
                      // （leading 容器已激活同源），未选中保持 surfaceContainerHighest
                      // （M3 规范骨架色不动）。light 完全保持 M3 规范。
                      color: selected
                          ? (isDark && auroraColors != null
                              ? auroraColors.onDeep.withValues(alpha: 0.16)
                              : scheme.primaryContainer)
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                    ),
                    child: Center(
                      child: Text(e, style: const TextStyle(fontSize: 24)),
                    ),
                  ),
                );
              }).toList(),
            ),
            AppSpacing.gapMd,

            // 名称
            TextField(
              controller: _nameCtrl,
              maxLength: 10,
              onChanged: (_) => _markNameTouched(),
              decoration: InputDecoration(
                labelText: '名称（必填）',
                hintText: '如：知心姐姐',
                counterText: '',
                errorText: _nameTouched && _nameCtrl.text.trim().isEmpty
                    ? '名称不能为空'
                    : null,
              ),
            ),
            AppSpacing.gapSm,

            // 描述
            TextField(
              controller: _descCtrl,
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: '描述（选填）',
                hintText: '一句话介绍角色风格',
              ),
            ),
            AppSpacing.gapMd,

            // System Prompt
            Text(
              'System Prompt（必填，≤2000 字）',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            AppSpacing.gapSm,
            TextField(
              controller: _promptCtrl,
              maxLines: 6,
              maxLength: 2000,
              onChanged: (_) => _markPromptTouched(),
              decoration: InputDecoration(
                errorText: _promptTouched && _promptCtrl.text.trim().isEmpty
                    ? 'System Prompt 不能为空'
                    : null,
                hintText: '''
【人设】
...

【说话方式】
- ...
- ...''',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
