import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_input_variant.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/agreement_checkbox.dart';
import '../../../core/widgets/entrance.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/top_notification.dart';
import '../providers/login_view_model.dart';

/// 登录页面。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _obscurePassword = true;
  bool _agreed = false;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onLogin() {
    if (!_formKey.currentState!.validate()) return;
    if (!_agreed) {
      TopNotification.showInfo('请先阅读并同意《用户协议》与《隐私政策》');
      return;
    }
    ref
        .read(loginViewModelProvider.notifier)
        .login(_usernameController.text.trim(), _passwordController.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pageState = ref.watch(loginViewModelProvider);
    final isLoading = pageState is LoginPageLoading;

    ref.listen(loginViewModelProvider, (prev, next) {
      if (next is LoginPageError && prev is! LoginPageError) {
        TopNotification.showError(next.message);
      }
    });

    // PR2 ③：暗色下 auth 场景切换为「filled:false + 下划线 + focus primary 2dp」
    // 视觉（[AppInputVariant.authDark]），让 Logo / 极光背景透出，呼应
    // 「沉浸输入」语义。light 模式下变体返回 null → 不注入、沿用基线。
    final authVariant = AppInputVariant.forBrightness(theme);
    final body = _buildLoginForm(context, theme, scheme, isLoading);
    if (authVariant == null) return body;
    return Theme(
      data: theme.copyWith(inputDecorationTheme: authVariant),
      child: body,
    );
  }

  Widget _buildLoginForm(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    bool isLoading,
  ) {
    return NebulaScaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 优雅解法（1.11）：用 minHeight=视口高度约束内容。
            //   · 无键盘/内容不足视口：强制撑满 → Column 居中，Logo 居中美观；
            //   · 键盘弹起视口变矮、内容高于视口：约束失效，内容按自然高度从顶部排列，
            //     由 SingleChildScrollView 滚动，顶部 Logo/标题始终可见、不被裁切。
            return SingleChildScrollView(
              // M3: 页面水平 24dp 内边距
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Entrance(
                          scaleBegin: 0.8,
                          duration: AppMotion.slow,
                          child: Container(
                            width: 100,
                            height: 100,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: AppColors.auroraGradient,
                              ),
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusXl,
                              ),
                              boxShadow: AppElevation.glow(
                                AppColors.aurora,
                                opacity: 0.5,
                                blur: 36,
                                spread: -4,
                                offset: const Offset(0, 10),
                              ),
                            ),
                            child: const Icon(
                              Icons.chat_bubble_outline,
                              size: 52,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      AppSpacing.gapLg,
                      Entrance(
                        slideBegin: const Offset(0, 0.2),
                        delay: AppMotion.fast,
                        duration: AppMotion.slow,
                        // 外层 RepaintBoundary 隔离父级重建对 ShaderMask 重跑的牵连——
                        // 未隔离时父级（Page）任何 rebuild 都会让 createShader 重新执行，
                        // 1 帧多次创建 Shader 是 09-08 性能 profile 中观察到的次要开销点。
                        child: RepaintBoundary(
                          child: ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: AppColors.auroraGradient,
                            ).createShader(bounds),
                            child: Text(
                              'Nebula Chat',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                // ShaderMask 以渐变覆盖白色文本，白色仅作 modulate 载体。
                                color: Colors.white,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // M3: 48dp 重大分隔
                      AppSpacing.gapXxl,
                      AppSpacing.gapXxl,
                      TextFormField(
                        controller: _usernameController,
                        decoration: const InputDecoration(
                          labelText: '用户名',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        textInputAction: TextInputAction.next,
                        validator: (v) {
                          final t = v?.trim() ?? '';
                          if (t.isEmpty) return '请输入用户名';
                          if (t.length < 3 || t.length > 32) {
                            return '用户名长度需为 3-32 位';
                          }
                          return null;
                        },
                      ),
                      AppSpacing.gapLg,
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _onLogin(),
                        decoration: InputDecoration(
                          labelText: '密码',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) return '请输入密码';
                          if (v.length < 6) return '密码至少 6 位';
                          return null;
                        },
                      ),
                      AppSpacing.gapXl,
                      AgreementCheckbox(
                        value: _agreed,
                        onChanged: (v) => setState(() => _agreed = v),
                        onTapUserAgreement: () =>
                            context.push(RoutePaths.userAgreement),
                        onTapPrivacyPolicy: () =>
                            context.push(RoutePaths.privacyPolicy),
                      ),
                      AppSpacing.gapMd,
                      Builder(
                        builder: (context) {
                          // 未勾选协议时按钮禁用，用 Tooltip 提示禁用原因；
                          // 本 SDK 的 Tooltip 无 enabled 参数，且断言要求
                          // message/richMessage 二选一非空，故不能用 message:null
                          // 「关闭」它（勾选切换时会触发断言崩溃）。这里改为：
                          // 仅未勾选时用 Tooltip 包裹按钮，已勾选则直接返回按钮，
                          // 交互效果与原来一致（禁用时长按提示、启用时无提示）。
                          // isLoading 时**不**把按钮置为 disabled：disabled 状态下
                          // 背景采用 M3 默认的 onSurface@12%（暗色 surface 之上渲染
                          // 近似全黑），而 `onPrimary` 是暗色极光主题下的深紫
                          // （L≈0.03），两者对比度几乎为零，loading 会"消失"。
                          // 保持 active 视觉后，背景仍为 primary 亮紫，loading 用
                          // onPrimary 在 primary 上是高对比度（深紫 vs 亮紫）。
                          // 防重入由 LoginNotifier 内部 `if (state is LoginPageLoading)`
                          // 守卫保障（M3 推荐：loading 时按钮保持 active 视觉）。
                          final button = FilledButton(
                            onPressed: !_agreed ? null : _onLogin,
                            // 移除显式 padding: 沿用全局主题
                            child: isLoading
                                ? SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: scheme.onPrimary,
                                    ),
                                  )
                                : const Text('登录'),
                          );
                          return _agreed
                              ? button
                              : Tooltip(
                                  message: '请先阅读并同意《用户协议》与《隐私政策》',
                                  child: button,
                                );
                        },
                      ),
                      AppSpacing.gapLg,
                      TextButton(
                        onPressed: () => context.push(RoutePaths.register),
                        child: const Text('没有账号？立即注册'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
