import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_icon_size.dart';

/// 图标工厂 Widget（THEME-06）。
///
/// 消除业务层 `Icon(Icons.x, color:, size:)` 散落：未显式传入 size/color 时
/// 默认走 [IconTheme.of]，与当前上下文的 IconTheme 家族（appBar / iconButton /
/// chip / listTile / bottomNav）保持一致；为 Phase 18 INJECT 图标迁移铺路。
///
/// `icon` 允许为 `null`（与 [Icon.icon] 一致），便于在 `icon != null` 守卫后
/// 直接透传，无需非空断言。
class NebulaIcon extends StatelessWidget {
  /// 目标 [IconData]（通常来自 [NebulaIconSet]），可为 `null`。
  final IconData? icon;

  /// 可选尺寸；缺省回落 [IconTheme.of] 的 size。
  final double? size;

  /// 可选颜色；缺省回落 [IconTheme.of] 的 color。
  final Color? color;

  /// 无障碍语义标签。
  final String? semanticLabel;

  const NebulaIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });

  /// 语义化尺寸构造：强制走 [AppIconSize] 令牌（[AppIconSemanticSize]），
  /// 避免业务层散落裸数字 size；颜色仍回落 [IconTheme.of]。
  NebulaIcon.semantic(
    this.icon,
    AppIconSemanticSize semanticSize, {
    super.key,
    this.color,
    this.semanticLabel,
  }) : size = AppIconSize.fromSemantic(semanticSize);

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: size ?? IconTheme.of(context).size,
      color: color ?? IconTheme.of(context).color,
      semanticLabel: semanticLabel,
    );
  }
}

/// 语义化图标映射表（THEME-07）。
///
/// 集中管理「业务语义 → Material Icon」的选择，下游不再散落 `Icons.xxx`；
/// 现有页面实际使用的图标以 grep 为准，保持图标外观不变，仅集中到本表便于
/// 后续迁移到自定义 SVG / 图标字体。
abstract final class NebulaIconSet {
  static const IconData home = Icons.home_outlined;
  static const IconData contacts = Icons.contacts_outlined;
  static const IconData settings = Icons.settings_outlined;
  static const IconData chat = Icons.chat_bubble_outline;
  static const IconData ai = Icons.auto_awesome;
  static const IconData search = Icons.search;
  static const IconData add = Icons.add;
  static const IconData back = Icons.arrow_back;
  static const IconData close = Icons.close;
  static const IconData send = Icons.send;
  static const IconData more = Icons.more_vert;
  static const IconData attach = Icons.attach_file;
  static const IconData edit = Icons.edit_outlined;
  static const IconData delete = Icons.delete_outline;
  static const IconData check = Icons.check;
  static const IconData notifications = Icons.notifications_none;
  static const IconData person = Icons.person_outline;
  static const IconData group = Icons.group_outlined;
  static const IconData emoji = Icons.emoji_emotions_outlined;
  static const IconData image = Icons.image_outlined;
  static const IconData mic = Icons.mic_none;
  static const IconData call = Icons.call_outlined;
  static const IconData video = Icons.videocam_outlined;
  static const IconData favorite = Icons.favorite_border;
  static const IconData link = Icons.link_outlined;
  static const IconData visibility = Icons.visibility_outlined;
  static const IconData download = Icons.download_outlined;
  static const IconData logout = Icons.logout;
}
