import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart';

/// 自定义角色（人格）创建/编辑页（T7 体系：基于 AssistantPersona）。
class CharacterCreatePage extends ConsumerStatefulWidget {
  final AssistantPersona? editPersona; // null = 创建模式

  const CharacterCreatePage({super.key, this.editPersona});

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
  bool _nameTouched = false;
  bool _promptTouched = false;

  static const _emojis = [
    '🤖', '🥶', '📚', '💫', '😏', '🤗', '😎', '🧐', '🥳', '😇',
    '🤓', '🦊', '🐱', '🐶', '🦄', '🐼', '🌟', '🔥', '💡', '🎯',
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl =
        TextEditingController(text: widget.editPersona?.name ?? '');
    _descCtrl =
        TextEditingController(text: widget.editPersona?.description ?? '');
    _promptCtrl =
        TextEditingController(text: widget.editPersona?.systemPrompt ?? '');
    if (widget.editPersona != null) {
      _selectedEmoji = widget.editPersona!.avatarEmoji;
    }
    _nameCtrl.addListener(_validate);
    _promptCtrl.addListener(_validate);
    _validate();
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
    final userId = ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ??
        '0';
    final persona = AssistantPersona(
      id: widget.editPersona?.id ?? const Uuid().v4(),
      userId: userId,
      name: _sanitize(_nameCtrl.text.trim()),
      createdAt: widget.editPersona?.createdAt ??
          DateTime.now().millisecondsSinceEpoch,
      avatarEmoji: _selectedEmoji,
      description: _sanitize(_descCtrl.text.trim()),
      systemPrompt: _sanitizePrompt(_promptCtrl.text.trim()),
      isBuiltin: false,
      sortOrder: widget.editPersona?.sortOrder ?? 0,
      maxTokens: widget.editPersona?.maxTokens ?? 2048,
    );

    final repo = ref.read(assistantSessionRepoProvider);
    await repo.upsertPersona(persona);
    if (!mounted) return;

    // 返回创建/编辑后的人格，便于调用方（角色选择面板）自动切换。
    Navigator.of(context).pop(persona);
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
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final isEdit = widget.editPersona != null;

    return NebulaScaffold(
      backgroundColor: isDark && auroraColors != null
          ? auroraColors.seedDeep
          : scheme.surface,
      appBar: NebulaAppBar(
        titleText: isEdit ? '编辑角色' : '创建角色',
        actions: [
          TextButton(
            onPressed: _valid ? _save : null,
            child: const Text('保存'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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

            TextField(
              controller: _descCtrl,
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: '描述（选填）',
                hintText: '一句话介绍角色风格',
              ),
            ),
            AppSpacing.gapMd,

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
