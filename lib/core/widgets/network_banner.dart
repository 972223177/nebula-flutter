import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

/// 网络状态 Material Banner（Phase 4）。
///
/// 监听 connectivity_plus，断连时顶部滑入 Banner，恢复后自动消失。
class NetworkBanner extends StatefulWidget {
  final Widget child;
  const NetworkBanner({super.key, required this.child});

  @override
  State<NetworkBanner> createState() => _NetworkBannerState();
}

class _NetworkBannerState extends State<NetworkBanner> {
  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _online = true;

  @override
  void initState() {
    super.initState();
    _sub = Connectivity().onConnectivityChanged.listen((results) {
      final online = !results.contains(ConnectivityResult.none);
      if (online != _online && mounted) {
        setState(() => _online = online);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      children: [
        if (!_online)
          // M3: 用 Container 自实现 Banner (MaterialBanner 在 M3 已被弱化),
          // 配色用 errorContainer,符合 M3 强调的柔和语义色。
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              border: Border(
                bottom: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.3),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.wifi_off, color: scheme.onErrorContainer, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '网络连接已断开',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {}),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onErrorContainer,
                    minimumSize: const Size(64, 36),
                  ),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ),
        Expanded(child: widget.child),
      ],
    );
  }
}
