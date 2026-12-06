import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/provider/openai_protocol.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/provider_error_hint.dart';

/// 是否暴露 Custom 高级选项（分支 B 守卫，D-13）。
///
/// `false`：仅暴露 openai / anthropic（分支 A 默认落地）；
/// `true`：额外暴露 Custom 端点高级选项（后续翻转启用，代码已保留守卫逻辑）。
const bool kExposeCustomEndpointOption = false;

/// Cloud Provider 编辑/新建 Sheet（CLOUD-07 / D-11）。
///
/// - 新建（`existing == null`）显示 [ProviderTypePicker]；编辑不显示。
/// - API Key 输入 `obscureText`。
/// - 端点 URL 输入 `hintText = provider.defaultEndpoint`。
/// - 拉 `listModels` 供模型下拉。
/// - 测试连接 + 保存 + 删除（Custom-only）。
class ProviderEditSheet extends ConsumerStatefulWidget {
  final CloudProvider? existing;
  final ProviderType? initialType;

  const ProviderEditSheet({
    super.key,
    this.existing,
    this.initialType,
  });

  /// 展示编辑 Sheet（返回 true 表示已保存/删除，供调用方刷新）。
  static Future<bool?> show(
    BuildContext context,
    WidgetRef ref, {
    CloudProvider? provider,
    bool existing = false,
  }) {
    return NebulaSheet.form<bool>(
      context: context,
      title: existing ? '编辑 Provider' : '添加 Provider',
      builder: (_, close) => ProviderEditSheet(
        existing: existing ? provider : null,
        // 新建分支默认 custom（OpenAI 内置已删，chat/completions 形态由
        // CustomEndpointProvider 覆盖；下拉 items 含 custom/anthropic，须保证
        // initialValue 在 items 中，否则断言崩溃）。
        initialType: provider?.id == 'anthropic'
            ? ProviderType.anthropic
            : ProviderType.custom,
      ),
    );
  }

  @override
  ConsumerState<ProviderEditSheet> createState() => _ProviderEditSheetState();
}

class _ProviderEditSheetState extends ConsumerState<ProviderEditSheet> {
  final _protocolController =
      ValueNotifier<ProviderProtocol>(ProviderProtocol.chatCompletions);
  final _apiKeyController = TextEditingController();
  final _endpointController = TextEditingController();
  final _modelController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  List<CloudModelInfo> _models = const [];
  bool _loadingModels = false;
  bool _saving = false;
  bool _testing = false;
  // API Key 明文切换（确认输入正确）。
  bool _obscureKey = true;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    _protocolController.value = widget.initialType == ProviderType.anthropic
        ? ProviderProtocol.anthropicMessages
        : ProviderProtocol.chatCompletions;
    final ex = widget.existing;
    if (ex != null) {
      // 编辑时载入**已保存的配置**（endpoint/model），而非内置默认端点——
      // 否则自定义端点（如 DeepSeek）会被默认 Anthropic URL 覆盖。
      final saved = ref.read(cloudProviderRegistryProvider).configFor(ex.id);
      _endpointController.text = saved?.endpoint.isNotEmpty == true
          ? saved!.endpoint
          : ex.defaultEndpoint;
      if (saved?.modelName.isNotEmpty == true) {
        _modelController.text = saved!.modelName;
      }
    }
    _loadExistingApiKey();
    _loadModels();
  }

  Future<void> _loadExistingApiKey() async {
    final ex = widget.existing;
    if (ex == null) return;
    final key = await ref
        .read(cloudProviderNotifierProvider.notifier)
        .readApiKey(ex.id);
    if (key != null && key.isNotEmpty) _apiKeyController.text = key;
  }

  Future<void> _loadModels() async {
    if (_loadingModels) return;
    setState(() => _loadingModels = true);
    final registry = ref.read(cloudProviderRegistryProvider);
    final providerId = _protocolController.value.providerId;
    final provider = registry.get(providerId);
    if (provider == null) {
      setState(() => _loadingModels = false);
      return;
    }
    final models = await provider.listModels(
      ProviderConfig(
        providerId: providerId,
        apiKey: _apiKeyController.text,
        endpoint: _endpointController.text.isEmpty
            ? provider.defaultEndpoint
            : _endpointController.text,
      ),
    );
    if (mounted) {
      setState(() {
        _models = models;
        _loadingModels = false;
      });
    }
  }

  @override
  void dispose() {
    _protocolController.dispose();
    _apiKeyController.dispose();
    _endpointController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final ex = widget.existing;
    final providerId = ex?.id ?? _protocolController.value.providerId;
    // 直接用输入框中的值测试连接（新建未保存时存储中无 Key，读已存 Key 必失败）。
    final provider = ref.read(cloudProviderRegistryProvider).get(providerId);
    if (provider == null) {
      TopNotification.showError('未找到 Provider');
      return;
    }
    // 问题 1（TopBanner 方案）：用全局 Overlay 的 TopNotification，显示在
    // modal barrier 之上，不会像 SnackBar 被 bottomsheet 遮挡。
    setState(() => _testing = true);
    TestResult result;
    try {
      result = await provider.testConnection(
        ProviderConfig(
          providerId: providerId,
          apiKey: _apiKeyController.text.trim(),
          endpoint: _endpointController.text.trim().isEmpty
              ? provider.defaultEndpoint
              : _endpointController.text.trim(),
          modelName: _modelController.text.trim(),
        ),
      );
    } catch (e) {
      result = TestResult(ok: false, latency: Duration.zero, error: '$e');
    }
    if (!mounted) return;
    setState(() => _testing = false);
    if (result.ok) {
      TopNotification.showSuccess('连接成功 · ${result.latency.inMilliseconds}ms');
    } else {
      // 不展示原始 Exception，给可执行的用户引导（原始详情已 debugPrint）。
      TopNotification.showError(formatTestError(result.error));
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final config = ProviderConfig(
      providerId: _protocolController.value.providerId,
      apiKey: _apiKeyController.text.trim(),
      endpoint: _endpointController.text.trim(),
      modelName: _modelController.text.trim(),
    );
    // WR-05：saveProvider 异常须复位 _saving 并提示，避免按钮永久禁用。
    try {
      await ref
          .read(cloudProviderNotifierProvider.notifier)
          .saveProvider(config);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        TopNotification.showError(formatSaveError(e));
      }
    }
  }

  Future<void> _delete() async {
    final ex = widget.existing;
    if (ex == null) return;
    await ref
        .read(cloudProviderNotifierProvider.notifier)
        .deleteProvider(ex.id);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.lg,
        bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.lg,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 标题由 NebulaSheet.form 的 sheet 头提供，此处不再重复渲染。
              // 新建时显示 ProviderTypePicker。
              if (_isNew) _buildTypePicker(context),
              if (_isNew) const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _apiKeyController,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  hintText: 'sk-...',
                  // 显示/隐藏密钥切换，便于确认输入的 API Key 是否正确。
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                    ),
                    onPressed: () =>
                        setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
                // WR-06：Key 为必填，空 Key 无法完成鉴权，保存前强校验。
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? '请输入 API Key'
                    : null,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _endpointController,
                decoration: InputDecoration(
                  labelText: '端点 URL',
                  hintText: widget.existing?.defaultEndpoint ?? '',
                ),
                // AR-1：非 HTTPS 端点（非本机回环）保存前阻止，给引导提示。
                validator: (v) {
                  final url = v?.trim() ?? '';
                  if (url.isEmpty) return null;
                  final err = validateEndpointScheme(url);
                  return err;
                },
              ),
              const SizedBox(height: AppSpacing.md),
              _buildModelField(context),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving || _testing ? null : _testConnection,
                      child: Text(_testing ? '测试中…' : '测试连接'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving || _testing ? null : _save,
                      child: Text(_saving ? '保存中…' : '保存'),
                    ),
                  ),
                ],
              ),
              if (!_isNew && _isCustom(widget.existing!))
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: TextButton(
                    onPressed: _delete,
                    child: Text('删除', style: TextStyle(color: scheme.error)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isCustom(CloudProvider p) =>
      p.id == 'custom' || !p.defaultEndpoint.contains('api.');

  /// 新建时暴露 Provider 协议选择（问题 2/3）。
  ///
  /// 用自定义选项卡替代 `DropdownButtonFormField`（后者下拉不符合极光主题且
  /// 宽度溢出 sheet）。按**协议**选择：Responses API / Chat Completions /
  /// Anthropic Messages（`kExposeCustomEndpointOption=true` 时另含 Custom）。
  ///
  /// 说明（问题 3）：所有 runtime 统一返回文本流，结构化输出经各协议自身的
  /// 受控解码（OpenAI `json_schema` / Anthropic `tools`），无需跨协议格式转换。
  Widget _buildTypePicker(BuildContext context) {
    final colors = Theme.of(context).extension<AuroraColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final bg = sectionBg(context);
    final protocols = <ProviderProtocol>[
      ProviderProtocol.responsesApi,
      ProviderProtocol.chatCompletions,
      ProviderProtocol.anthropicMessages,
      if (kExposeCustomEndpointOption) ProviderProtocol.custom,
    ];
    final selected = _protocolController.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '提供商协议',
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: context.shapeTokens.radiusMd,
          ),
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            children: [
              for (var i = 0; i < protocols.length; i++) ...[
                _ProtocolOption(
                  protocol: protocols[i],
                  selected: selected == protocols[i],
                  onTap: () {
                    if (_protocolController.value == protocols[i]) return;
                    _protocolController.value = protocols[i];
                    _loadModels();
                  },
                ),
                if (i < protocols.length - 1)
                  Divider(
                    height: 1,
                    color: isDark
                        ? colors?.onDeep.withValues(alpha: 0.08)
                        : scheme.outlineVariant.withValues(alpha: 0.3),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModelField(BuildContext context) {
    if (_loadingModels) {
      return const LinearProgressIndicator();
    }
    if (_models.isEmpty) {
      return TextFormField(
        controller: _modelController,
        decoration: const InputDecoration(
          labelText: '模型',
          hintText: 'gpt-4o / claude-3-5-sonnet / 其他',
        ),
      );
    }
    return DropdownButtonFormField<String>(
      initialValue: _modelController.text.isEmpty ? null : _modelController.text,
      items: [
        for (final m in _models)
          DropdownMenuItem(value: m.id, child: Text(m.label)),
      ],
      onChanged: (v) {
        if (v != null) _modelController.text = v;
      },
      decoration: const InputDecoration(labelText: '选择模型'),
    );
  }
}

/// 协议选择行（问题 2/3：极光主题、宽度贴合 sheet）。
///
/// 选中态用自定义圆点指示器（**禁用 `Radio(groupValue)`**，见禁用清单），
/// 背景经 `isDark` 守卫 + `AuroraColors` 派生。
class _ProtocolOption extends StatelessWidget {
  final ProviderProtocol protocol;
  final bool selected;
  final VoidCallback onTap;

  const _ProtocolOption({
    required this.protocol,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AuroraColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final fg = selected
        ? (isDark ? colors?.onDeep : scheme.primary)
        : scheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: context.shapeTokens.radiusSm,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected
              ? (isDark
                  ? colors?.onDeep.withValues(alpha: 0.12)
                  : scheme.primaryContainer.withValues(alpha: 0.4))
              : Colors.transparent,
          borderRadius: context.shapeTokens.radiusSm,
        ),
        child: Row(
          children: [
            // 自定义选中圆点（非 Radio）。
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? (isDark ? colors?.aurora ?? scheme.primary : scheme.primary)
                      : scheme.outlineVariant,
                  width: 2,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDark
                              ? colors?.aurora ?? scheme.primary
                              : scheme.primary,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    protocol.label,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    protocol.description,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
