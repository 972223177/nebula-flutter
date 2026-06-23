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
    return Column(
      children: [
        if (!_online)
          MaterialBanner(
            content: const Text('网络连接已断开'),
            leading: const Icon(Icons.wifi_off),
            actions: [
              TextButton(
                onPressed: () => setState(() {}),
                child: const Text('关闭'),
              ),
            ],
          ),
        Expanded(child: widget.child),
      ],
    );
  }
}
