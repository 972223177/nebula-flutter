import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/agreement_checkbox.dart';
import 'package:nebula_flutter/core/widgets/agreement_dialog_content.dart';
import 'package:nebula_flutter/core/widgets/entrance.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_logo.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/auth/providers/login_view_model.dart';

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

  Future<void> _onLogin() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_agreed) {
      final agreed = await _showAgreementDialog(context);
      if (!agreed) return;
      if (!mounted) return;
      setState(() => _agreed = true);
    }
    ref
        .read(loginViewModelProvider.notifier)
        .login(_usernameController.text.trim(), _passwordController.text);
  }

  /// 未勾选协议时提交表单弹出确认弹窗：引导用户阅读并同意协议。
  ///
  /// 返回 true 表示用户点击「同意并继续」（调用方应勾选协议并继续提交）；
  /// false 表示取消（不提交）。弹窗内容内链接可跳转到用户协议 / 隐私政策页。
  Future<bool> _showAgreementDialog(BuildContext context) {
    return NebulaDialog.show(
      context,
      title: '同意用户协议与隐私政策',
      confirmText: '同意并继续',
      cancelText: '取消',
      contentSlot: (_) => AgreementDialogContent(
        onTapUserAgreement: () => context.push(RoutePaths.userAgreement),
        onTapPrivacyPolicy: () => context.push(RoutePaths.privacyPolicy),
      ),
    );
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

    return _buildLoginForm(context, theme, scheme, isLoading);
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
                  // onUserInteraction：字段被交互后实时校验，输入改正为合法时
                  // 错误提示立即消失（无需再次提交）；默认 disabled 会在首次
                  // 提交失败后将错误一直保留到下次提交。
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(
                        child: Entrance(
                          scaleBegin: 0.8,
                          duration: AppMotion.slow,
                          child: NebulaLogo(),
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
                            // 扩展缺省时回落 scheme 语义色渐变，避免强解崩溃。
                            shaderCallback: (bounds) =>
                                (theme.extension<AuroraColors>()?.auroraGradient ??
                                        LinearGradient(
                                          colors: <Color>[
                                            scheme.tertiary,
                                            scheme.primary,
                                          ],
                                        ))
                                    .createShader(bounds),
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
                      // 未勾选协议时按钮保持可点击：点击会弹出「同意协议」确认弹窗
                      // （见 [_showAgreementDialog]），点「同意并继续」即勾选协议并
                      // 继续提交，比直接禁用按钮 + Tooltip 更可发现。
                      // isLoading 时**不**把按钮置为 disabled：disabled 状态下背景
                      // 采用 M3 默认的 onSurface@12%（暗色 surface 之上渲染近似全黑），
                      // 而 `onPrimary` 是暗色极光主题下的深紫（L≈0.03），对比度几乎
                      // 为零，loading 会"消失"。保持 active 视觉后背景仍为 primary 亮紫，
                      // loading 用 onPrimary 在 primary 上高对比度（深紫 vs 亮紫）。
                      // 防重入由 LoginNotifier 内部 `if (state is LoginPageLoading)`
                      // 守卫保障（M3 推荐：loading 时按钮保持 active 视觉）。
                      FilledButton(
                        onPressed: _onLogin,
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
