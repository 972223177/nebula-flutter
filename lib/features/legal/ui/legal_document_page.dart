import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';

/// 法律文档展示页（用户协议 / 隐私政策）。
///
/// 通用占位页：通过构造函数传入 [title] 与 [sections]，由路由层提供具体内容。
/// 文案为通用模板，后续可替换为后端下发或独立静态资源。
class LegalDocumentPage extends StatelessWidget {
  final String title;
  final List<LegalSection> sections;

  const LegalDocumentPage({
    super.key,
    required this.title,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return NebulaScaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '生效日期：2025 年 1 月 1 日',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              AppSpacing.gapLg,
              ...sections.expand(
                (s) => [
                  Semantics(
                    header: true,
                    child: Text(
                      s.heading,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  AppSpacing.gapSm,
                  Text(
                    s.body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.6,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  AppSpacing.gapLg,
                ],
              ),
              Text(
                '如对本协议有任何疑问，可通过应用内反馈渠道与我们联系。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 文档段落：标题 + 正文。
class LegalSection {
  final String heading;
  final String body;
  const LegalSection(this.heading, this.body);
}

/// 《用户协议》内容（通用模板）。
const List<LegalSection> kUserAgreementSections = [
  LegalSection(
    '一、账户注册与安全',
    '您需提供真实、合法、有效的信息完成注册，并对账户下的所有活动负责。'
        '请妥善保管账号与密码，因保管不善导致的损失由您自行承担。',
  ),
  LegalSection(
    '二、用户行为规范',
    '您承诺不利用本服务从事违法违规、侵犯他人权益或干扰服务正常运行的行为，'
        '包括但不限于传播不良信息、进行网络攻击、冒充他人等。',
  ),
  LegalSection(
    '三、服务内容',
    '我们为您提供即时通讯及相关增值服务。我们保留在法律规定范围内调整、'
        '中止或终止部分服务功能的权利，并会尽合理方式提前通知。',
  ),
  LegalSection(
    '四、责任限制',
    '在适用法律允许的最大范围内，对于因不可抗力、第三方原因或您自身使用不当'
        '造成的损失，我们不承担赔偿责任。',
  ),
  LegalSection(
    '五、协议变更',
    '我们可能不时更新本协议。变更后协议将在应用内公示，继续使用服务即视为'
        '您接受更新后的条款。',
  ),
];

/// 《隐私政策》内容（通用模板）。
const List<LegalSection> kPrivacyPolicySections = [
  LegalSection(
    '一、我们收集的信息',
    '为提供并优化服务，我们可能收集您的账号信息、设备信息及您在使用中主动'
        '产生的内容。我们仅在必要范围内收集，且不会收集与服务无关的敏感信息。',
  ),
  LegalSection(
    '二、信息的使用',
    '收集的信息用于身份验证、消息投递、安全保障及功能改进。我们不会将您'
        '的个人信息用于上述目的之外的用途。',
  ),
  LegalSection(
    '三、信息的共享与披露',
    '除获得您的明确同意、履行法定义务或保护各方合法权益的必要情形外，'
        '我们不会向第三方披露您的个人信息。',
  ),
  LegalSection(
    '四、信息的存储与安全',
    '我们采用合理的技术与管理措施保护您的信息安全，并在达到存储期限或'
        '您注销账户后依规定删除或匿名化处理。',
  ),
  LegalSection(
    '五、您的权利',
    '您有权查询、更正您的个人信息，并在符合规定的情形下申请删除或注销账户。'
        '如需行使上述权利，可通过应用内渠道联系我们。',
  ),
];
