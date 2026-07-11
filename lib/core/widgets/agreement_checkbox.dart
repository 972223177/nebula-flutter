import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';

/// 登录/注册页底部的「用户协议」勾选组件（通用）。
///
/// 仅当用户勾选 [value] 后，调用方才允许提交表单（登录/注册）。
/// 《用户协议》《隐私政策》为可点击链接，点击后由 [onTapUserAgreement] /
/// [onTapPrivacyPolicy] 负责跳转查看，本身不切换勾选状态。
///
/// 勾选圈刻意保持紧凑（visualDensity + 轻微缩放），避免在大段正文旁显得突兀。
class AgreementCheckbox extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback onTapUserAgreement;
  final VoidCallback onTapPrivacyPolicy;

  const AgreementCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.onTapUserAgreement,
    required this.onTapPrivacyPolicy,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.bodySmall;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // 紧凑勾选圈，避免过大
        Transform.scale(
          scale: 0.85,
          child: Checkbox(
            value: value,
            onChanged: (v) => onChanged(v ?? false),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            splashRadius: 14,
          ),
        ),
        AppSpacing.gapSm,
        Expanded(
          child: RichText(
            text: TextSpan(
              style: textStyle?.copyWith(color: scheme.onSurfaceVariant),
              children: [
                const TextSpan(text: '我已阅读并同意'),
                _linkSpan(context, '《用户协议》', onTapUserAgreement),
                const TextSpan(text: '与'),
                _linkSpan(context, '《隐私政策》', onTapPrivacyPolicy),
              ],
            ),
          ),
        ),
      ],
    );
  }

  TextSpan _linkSpan(
    BuildContext context,
    String label,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return TextSpan(
      text: label,
      semanticsLabel: label,
      style: TextStyle(
        color: scheme.primary,
        fontWeight: FontWeight.w500,
      ),
      recognizer: TapGestureRecognizer()..onTap = onTap,
    );
  }
}
