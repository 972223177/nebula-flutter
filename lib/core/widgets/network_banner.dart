import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:nebula_flutter/core/widgets/notice_box.dart';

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
  bool _dismissed = false;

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
        if (!_online && !_dismissed)
          NoticeBox(
            type: NoticeType.error,
            variant: NoticeVariant.banner,
            icon: Icons.wifi_off,
            message: '网络连接已断开',
            actions: [
              TextButton(
                onPressed: () => setState(() => _dismissed = true),
                style: TextButton.styleFrom(
                  foregroundColor:
                      Theme.of(context).colorScheme.onErrorContainer,
                  minimumSize: const Size(64, 36),
                ),
                child: const Text('关闭'),
              ),
            ],
          ),
        Expanded(child: widget.child),
      ],
    );
  }
}
