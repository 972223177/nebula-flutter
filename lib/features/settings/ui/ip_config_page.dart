import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_host_resolver.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';

/// IP/Port 配置页面，用于开发环境切换后端服务器地址。
///
/// 仅在非 Release 模式下通过可拖拽悬浮按钮入口访问。
/// 切换后复用现有 Isolate，仅重建 gRPC ClientChannel，不重新登录。
class IPConfigPage extends ConsumerStatefulWidget {
  const IPConfigPage({super.key});

  @override
  ConsumerState<IPConfigPage> createState() => _IPConfigPageState();
}

class _IPConfigPageState extends ConsumerState<IPConfigPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  bool _switching = false;

  @override
  void initState() {
    super.initState();
    final connection = ref.read(grpcConnectionProvider);
    _hostController = TextEditingController(text: connection.currentHost ?? '');
    _portController = TextEditingController(
      text: connection.currentPort.toString(),
    );
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return NebulaScaffold(
      appBar: AppBar(title: const Text('服务器配置')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Host ──
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '服务器地址',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: _hostController,
                        enabled: !_switching,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          hintText: '例如 192.168.31.121',
                          prefixIcon: Icon(Icons.computer),
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? '请输入服务器地址' : null,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // ── Port ──
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '端口',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: _portController,
                        enabled: !_switching,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          hintText: '9090',
                          prefixIcon: Icon(Icons.settings_ethernet),
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return '请输入端口';
                          final port = int.tryParse(v.trim());
                          if (port == null || port < 1 || port > 65535) {
                            return '端口范围 1-65535';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),

              // ── 确认 ──
              // isLoading 时**不**把按钮置为 disabled：disabled 暗灰背景 +
              // 深色 onPrimary 在暗色极光下几乎不可见（详见 login_page 注释）。
              // 保持 active 视觉让 loading 用 onPrimary 在 primary 背景上
              // 高对比度；防重入由 _switching 本地 state + _submit 同步进入
              // 临界区保障（[_submit] 首行即 setState(_switching=true)，
              // 第二次点击进入 onPressed 时 _switching 已是 true）。
              FilledButton.icon(
                onPressed: _submit,
                icon: _switching
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.swap_horiz),
                label: Text(_switching ? '切换中…' : '确认切换'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(AppSpacing.touchTarget),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _switching = true);

    final host = _hostController.text.trim();
    final port = int.parse(_portController.text.trim());
    final connection = ref.read(grpcConnectionProvider);

    connection.switchHost(host: host, port: port);

    // 等待连接结果
    try {
      final event = await connection.onConnectionEvent
          .firstWhere(
            (e) =>
                e.type == ConnectionStateType.connected ||
                e.type == ConnectionStateType.fatal ||
                e.type == ConnectionStateType.error ||
                e.type == ConnectionStateType.disconnected,
          )
          .timeout(const Duration(seconds: 30));

      if (!mounted) return;

      if (event.type == ConnectionStateType.connected) {
        // 持久化新 IP，重启后不再用旧的
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(GrpcHostResolver.spKeyDevHost, '$host:$port');
        if (!mounted) return;
        TopNotification.showSuccess('已连接到 $host:$port');
        Navigator.of(context).pop();
      } else {
        final msg = event.message ?? '连接失败';
        TopNotification.showError('连接 $host:$port 失败: $msg');
        setState(() => _switching = false);
      }
    } on Exception catch (e) {
      if (!mounted) return;
      TopNotification.showError('连接超时: $e');
      setState(() => _switching = false);
    }
  }
}
