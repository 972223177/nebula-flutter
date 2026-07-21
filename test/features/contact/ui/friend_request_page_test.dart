import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';
import 'package:nebula_flutter/features/contact/providers/friend_request_view_model.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/contact/ui/friend_request_page.dart';

/// 直接返回 Ready 态（绕过真实网络/DB），操作按钮为 no-op。
class _FakeFRNotifier extends FriendRequestNotifier {
  final List<FriendRequestModel> reqs;

  _FakeFRNotifier(this.reqs);

  @override
  FriendRequestPageState scopedBuild() => FriendRequestPageReady(requests: reqs);

  @override
  Future<void> accept(int requestId) async {}

  @override
  Future<void> reject(int requestId) async {}
}

void main() {
  Future<void> pump(WidgetTester tester, List<FriendRequestModel> reqs) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          friendRequestViewModelProvider.overrideWith(() => _FakeFRNotifier(reqs)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const FriendRequestPage(),
        ),
      ),
    );
  }

  testWidgets('好友申请页 圆形操作按钮 应 提供 48x48 触摸目标', (tester) async {
    final req = const FriendRequestModel(
      requestId: 1,
      fromUid: 10,
      toUid: 2,
      fromUsername: 'bob',
      fromAvatar: '',
      status: FriendRequestStatus.PENDING,
      createdAt: 0,
    );
    await pump(tester, [req]);
    await tester.pumpAndSettle();

    // 视觉圆点为 36，但命中/点击区应外扩到 M3 最小触摸目标 48×48。
    final hitArea = find.byWidgetPredicate(
      (w) => w is SizedBox && w.width == 48 && w.height == 48,
    );
    expect(hitArea, findsWidgets);
    // 接受/拒绝两个圆形按钮均渲染（视觉圆点 36，命中区 48）。
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
  });
}
