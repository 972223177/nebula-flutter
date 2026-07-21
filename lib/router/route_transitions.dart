import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Android 专用页面过渡：**纯左右滑动**，保证系统「预测返回」（Predictive Back）
/// 手势下能看到上一页的滑动预览。
///
/// 内置的 [FadeThroughPageTransitionsBuilder]（淡入+微缩放）与 Android 默认的
/// Zoom 过渡都属于**不可逆位移**的过渡，会让边缘侧滑返回时看不到上一页预览而
/// 失效；[SharedAxisTransition] 虽为位移但仅用于 Chat 单路由。本实现用
/// [SlideTransition] 让进入/退出均沿 X 轴位移，完全可逆、可跟手预览。
///
/// 原为 app_theme.dart 中私有类 `_PredictiveSlidePageTransitionsBuilder`，
/// Phase 19 迁出并公开化以便跨文件引用和测试。
class PredictiveSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const PredictiveSlidePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(animation),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-1 / 3, 0),
        ).animate(secondaryAnimation),
        child: child,
      ),
    );
  }
}

/// 路由过渡工厂，提供命名构造器供 GoRoute pageBuilder 使用。
///
/// 所有路由过渡定义集中在此文件，避免各 route 重复内联 CustomTransitionPage。
class AppRouteTransitions {
  /// Chat 页面 SharedAxis 过渡工厂。
  ///
  /// 水平 X 轴侧滑，与全局 pageTransitionsTheme 的 FadeThrough 形成可见的层次。
  /// 参数对齐 chat 当前的 CustomTransitionPage 行为（400ms 过渡 / 320ms 返回）。
  ///
  /// 使用方式：
  /// ```dart
  /// pageBuilder: (context, state) => AppRouteTransitions.sharedAxisChat(
  ///   key: state.pageKey,
  ///   child: ChatPage(conversationId: state.pathParameters['conversationId']!),
  /// ),
  /// ```
  static CustomTransitionPage<void> sharedAxisChat({
    required LocalKey key,
    required Widget child,
  }) {
    return CustomTransitionPage<void>(
      key: key,
      child: child,
      transitionDuration: const Duration(milliseconds: 400),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return SharedAxisTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.horizontal,
          fillColor: Theme.of(context).colorScheme.surface,
          child: child,
        );
      },
    );
  }
}
