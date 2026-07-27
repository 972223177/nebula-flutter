import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 未勾选协议、提交表单时弹出的「同意协议」确认弹窗的 content。
///
/// 复用 [AgreementCheckbox] 的链接管理约定：recognizer 由本 State 托管并
/// dispose，避免每次 build 新建 [TapGestureRecognizer] 却从不释放导致的泄漏。
/// 点击链接跳转由调用方注入（通常 [context.push] 到用户协议 / 隐私政策页）。
class AgreementDialogContent extends StatefulWidget {
  final VoidCallback onTapUserAgreement;
  final VoidCallback onTapPrivacyPolicy;

  const AgreementDialogContent({
    super.key,
    required this.onTapUserAgreement,
    required this.onTapPrivacyPolicy,
  });

  @override
  State<AgreementDialogContent> createState() => _AgreementDialogContentState();
}

class _AgreementDialogContentState extends State<AgreementDialogContent> {
  late final TapGestureRecognizer _userAgreementRecognizer;
  late final TapGestureRecognizer _privacyPolicyRecognizer;

  @override
  void initState() {
    super.initState();
    _userAgreementRecognizer = TapGestureRecognizer()
      ..onTap = widget.onTapUserAgreement;
    _privacyPolicyRecognizer = TapGestureRecognizer()
      ..onTap = widget.onTapPrivacyPolicy;
  }

  @override
  void didUpdateWidget(covariant AgreementDialogContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onTapUserAgreement != widget.onTapUserAgreement) {
      _userAgreementRecognizer.onTap = widget.onTapUserAgreement;
    }
    if (oldWidget.onTapPrivacyPolicy != widget.onTapPrivacyPolicy) {
      _privacyPolicyRecognizer.onTap = widget.onTapPrivacyPolicy;
    }
  }

  @override
  void dispose() {
    _userAgreementRecognizer.dispose();
    _privacyPolicyRecognizer.dispose();
    super.dispose();
  }

  TextSpan _link(
    BuildContext context,
    String label,
    TapGestureRecognizer recognizer,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return TextSpan(
      text: label,
      semanticsLabel: label,
      style: TextStyle(
        color: scheme.primary,
        fontWeight: FontWeight.w500,
      ),
      recognizer: recognizer,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.bodyMedium;
    return RichText(
      text: TextSpan(
        style: textStyle?.copyWith(color: scheme.onSurfaceVariant),
        children: [
          const TextSpan(text: '在继续使用 Nebula Chat 前，请阅读并同意'),
          _link(context, '《用户协议》', _userAgreementRecognizer),
          const TextSpan(text: '与'),
          _link(context, '《隐私政策》', _privacyPolicyRecognizer),
          const TextSpan(
            text: '。点击「同意并继续」即表示你已理解并同意上述条款。',
          ),
        ],
      ),
    );
  }
}
