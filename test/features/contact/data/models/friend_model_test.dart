import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';

void main() {
  group('FriendRequestModel status 枚举', () {
    test('默认 status 应 为 pending', () {
      const m = FriendRequestModel(requestId: 1, fromUid: 1, toUid: 2);
      expect(m.status, FriendRequestStatus.PENDING);
    });

    test('fromJson 应 将整型 status 映射为枚举', () {
      final m = FriendRequestModel.fromJson(<String, dynamic>{
        'requestId': 1,
        'fromUid': 1,
        'toUid': 2,
        'status': 1,
      });
      expect(m.status, FriendRequestStatus.ACCEPTED);
    });

    test('fromJson 缺省 status 应 兜底为 pending', () {
      final m = FriendRequestModel.fromJson(<String, dynamic>{
        'requestId': 1,
        'fromUid': 1,
        'toUid': 2,
      });
      expect(m.status, FriendRequestStatus.PENDING);
    });

    test('fromJson 非法整型 status 应 兜底为 pending', () {
      final m = FriendRequestModel.fromJson(<String, dynamic>{
        'requestId': 1,
        'fromUid': 1,
        'toUid': 2,
        'status': 99,
      });
      expect(m.status, FriendRequestStatus.PENDING);
    });

    test('toJson 应 输出整型 status', () {
      const m = FriendRequestModel(
        requestId: 1,
        fromUid: 1,
        toUid: 2,
        status: FriendRequestStatus.REQUEST_REJECTED,
      );
      expect(m.toJson()['status'], FriendRequestStatus.REQUEST_REJECTED.value);
    });

    test('copyWith 应 仅替换指定字段', () {
      const m = FriendRequestModel(requestId: 1, fromUid: 1, toUid: 2);
      final updated = m.copyWith(status: FriendRequestStatus.ACCEPTED);
      expect(updated.status, FriendRequestStatus.ACCEPTED);
      expect(updated.requestId, 1);
    });
  });
}
