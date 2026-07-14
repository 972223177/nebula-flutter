import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_engine.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';
import 'package:nebula_flutter/core/widgets/operation_loading.dart';
import 'package:nebula_flutter/features/settings/data/repositories/settings_repository.dart';
import 'package:nebula_flutter/features/settings/providers/privacy_notifier.dart';
import 'package:nebula_flutter/features/settings/providers/settings_repository_provider.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

// ── Fakes ──

class _FakeEngine extends GrpcEngine {
  _FakeEngine() : super(getToken: () => null);
}

class _FakeCodec extends GrpcCodec {
  _FakeCodec()
      : super(
          _FakeEngine(),
          unauthorizedHandler: GrpcUnauthorizedHandler(
            _FakeEngine(),
            refresh: () async {},
            getToken: () => null,
          ),
        );
}

class _FakeSettingsRepo extends SettingsRepository {
  _FakeSettingsRepo() : super(codec: _FakeCodec());

  bool called = false;
  FriendApprovalMode nextMode = FriendApprovalMode.AUTO_ACCEPT;
  Exception? nextError;

  @override
  Future<GetPrivacyResp> getPrivacy() async {
    called = true;
    if (nextError != null) throw nextError!;
    return GetPrivacyResp()..friendApproval = nextMode;
  }
}

void main() {
  group('PrivacyNotifier.load', () {
    test('后台加载不应激活全局 LoadingBarrier 遮罩', () async {
      final repo = _FakeSettingsRepo();
      final container = ProviderContainer(
        overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      );

      await container.read(privacyNotifierProvider.notifier).load();

      expect(repo.called, isTrue);
      // 关键断言：后台加载不得触发阻塞式、不可手动关闭的全局 loading 遮罩，
      // 否则在弱网/请求挂起时会一直卡在屏幕上无法 dismiss。
      expect(container.read(operationNotifierProvider).isActive, isFalse);
      // 同时应正确更新 state
      expect(container.read(privacyNotifierProvider),
          FriendApprovalMode.AUTO_ACCEPT);
    });

    test('加载失败时保留默认值且不激活遮罩', () async {
      final repo = _FakeSettingsRepo()..nextError = Exception('boom');
      final container = ProviderContainer(
        overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      );

      await container.read(privacyNotifierProvider.notifier).load();

      expect(container.read(operationNotifierProvider).isActive, isFalse);
      expect(container.read(privacyNotifierProvider),
          FriendApprovalMode.WAIT_APPROVAL);
    });
  });
}
