import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/theme/app_input_variant.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/agreement_checkbox.dart';
import '../../../core/widgets/entrance.dart';
import '../../../core/widgets/nebula_app_bar.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/top_notification.dart';
import '../providers/register_view_model.dart';

/// 注册页面。
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _agreed = false;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _nicknameController.dispose();
    super.dispose();
  }

  void _onRegister() {
    if (!_formKey.currentState!.validate()) return;
    if (!_agreed) {
      TopNotification.showInfo('请先阅读并同意《用户协议》与《隐私政策》');
      return;
    }
    ref
        .read(registerViewModelProvider.notifier)
        .register(
          username: _usernameController.text.trim(),
          password: _passwordController.text,
          nickname: _nicknameController.text.trim(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pageState = ref.watch(registerViewModelProvider);
    final isLoading = pageState is RegisterPageLoading;

    ref.listen(registerViewModelProvider, (prev, next) {
      if (next is RegisterPageError && prev is! RegisterPageError) {
        TopNotification.showError(next.message);
      }
    });

    // PR2 ③：暗色下 auth 场景切换为「filled:false + 下划线 + focus primary 2dp」
    // 视觉（[AppInputVariant.authDark]），让 Logo / 极光背景透出，呼应
    // 「沉浸输入」语义。light 模式下变体返回 null → 不注入、沿用基线。
    final authVariant = AppInputVariant.forBrightness(theme);
    final body = _buildRegisterForm(context, theme, scheme, isLoading);
    if (authVariant == null) return body;
    return Theme(
      data: theme.copyWith(inputDecorationTheme: authVariant),
      child: body,
    );
  }

  Widget _buildRegisterForm(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    bool isLoading,
  ) {
    return NebulaScaffold(
      appBar: const NebulaAppBar(titleText: '注册'),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 优雅解法（1.11）：用 minHeight=视口高度约束内容。
            //   · 无键盘/内容不足视口：强制撑满 → Column 居中，标题居中美观；
            //   · 键盘弹起视口变矮、内容高于视口：约束失效，内容按自然高度从顶部排列，
            //     由 SingleChildScrollView 滚动，顶部标题始终可见、不被裁切。
            return SingleChildScrollView(
              padding: AppSpacing.pageHorizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Entrance(
                  slideBegin: const Offset(0, 0.06),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppSpacing.gapXl,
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
                          controller: _nicknameController,
                          decoration: const InputDecoration(
                            labelText: '昵称',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                          textInputAction: TextInputAction.next,
                          validator: (v) =>
                              v == null || v.trim().isEmpty ? '请输入昵称' : null,
                        ),
                        AppSpacing.gapLg,
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.next,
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
                        AppSpacing.gapLg,
                        TextFormField(
                          controller: _confirmPasswordController,
                          obscureText: _obscureConfirm,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _onRegister(),
                          decoration: InputDecoration(
                            labelText: '确认密码',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscureConfirm
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () => setState(
                                () => _obscureConfirm = !_obscureConfirm,
                              ),
                            ),
                          ),
                          validator: (v) {
                            if (v == null || v.isEmpty) return '请确认密码';
                            if (v != _passwordController.text) return '两次密码不一致';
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
                            // isLoading 时**不**把按钮置为 disabled：见 login_page
                            // 注释的同款根因（disabled 暗灰背景 + 深色 onPrimary =
                            // 几乎不可见）。保持 active 视觉后 loading 用 onPrimary
                            // 在 primary 背景上高对比度。防重入由 RegisterNotifier
                            // 内部 `if (state is RegisterPageLoading) return;` 保障。
                            final button = FilledButton(
                              onPressed: !_agreed ? null : _onRegister,
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                              ),
                              child: isLoading
                                  ? SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: scheme.onPrimary,
                                      ),
                                    )
                                  : const Text('注册'),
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
                          onPressed: () => context.pop(),
                          child: const Text('已有账号？返回登录'),
                        ),
                      ],
                    ),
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
