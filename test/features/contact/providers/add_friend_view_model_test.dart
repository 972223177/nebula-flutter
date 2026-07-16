import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/features/contact/providers/add_friend_view_model.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 隔离 ContactNotifier，仅 fake 搜索相关两个方法，绕过 DB / 推送订阅。
class _FakeContactNotifier extends ContactNotifier {
  List<UserBrief> users = [];
  Map<int, FriendRelationStatus> statuses = {};

  @override
  ContactState scopedBuild() => const ContactLoading();

  @override
  Future<SearchUserResp> searchUser(
    String keyword, {
    ReadOnlyCancelToken? cancelToken,
  }) async {
    return SearchUserResp(users: users);
  }

  @override
  Future<FriendBatchCheckRelationResp> batchCheckRelations(
    List<int> uids, {
    ReadOnlyCancelToken? cancelToken,
  }) async {
    return FriendBatchCheckRelationResp(
      items: uids
          .map((u) => FriendRelationItem(
                uid: Int64(u),
                status: statuses[u] ?? FriendRelationStatus.NONE,
              ))
          .toList(),
    );
  }
}

void main() {
  group('AddFriendNotifier', () {
    late ProviderContainer container;
    late _FakeContactNotifier fakeContact;

    setUp(() {
      fakeContact = _FakeContactNotifier()
        ..users = [UserBrief(uid: Int64(1), username: 'alice')];
      container = ProviderContainer(
        overrides: [
          contactNotifierProvider.overrideWith(() => fakeContact),
        ],
      );
      // 保持 autoDispose provider 存活（测试中无 UI watch，否则会在定时器触发前被 dispose）。
      container.listen(addFriendViewModelProvider, (_, _) {});
      addTearDown(container.dispose);
    });

    AddFriendPageState readState() =>
        container.read(addFriendViewModelProvider);
    AddFriendNotifier readVm() =>
        container.read(addFriendViewModelProvider.notifier);

    Future<void> waitResults() async {
      for (int i = 0; i < 40; i++) {
        if (readState() is AddFriendPageResults) return;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      fail('未在 1s 内进入 AddFriendPageResults');
    }

    test('onSearchChanged 应 触发搜索并进入结果态', () async {
      readVm().onSearchChanged('alice');
      await waitResults();
      final s = readState() as AddFriendPageResults;
      expect(s.users, hasLength(1));
      expect(s.users.first.username, 'alice');
    });

    test('refresh 应 重跑上次搜索并刷新结果', () async {
      readVm().onSearchChanged('alice');
      await waitResults();
      // 改变 fake 返回值，验证 refresh 会重新拉取。
      fakeContact.users = [UserBrief(uid: Int64(2), username: 'bob')];
      final ok = await readVm().refresh();
      expect(ok, isTrue);
      final s = readState() as AddFriendPageResults;
      expect(s.users, hasLength(1));
      expect(s.users.first.username, 'bob');
    });

    test('refresh 无有效关键词 应 返回 false 且不发请求', () async {
      final ok = await readVm().refresh();
      expect(ok, isFalse);
      expect(readState(), isA<AddFriendPageIdle>());
    });

    test('搜索结果 关系状态 应 经 batchCheck 映射', () async {
      fakeContact.statuses = {1: FriendRelationStatus.FRIEND};
      readVm().onSearchChanged('alice');
      await waitResults();
      final s = readState() as AddFriendPageResults;
      expect(s.statusOf(1), FriendRelationStatus.FRIEND);
    });
  });
}
