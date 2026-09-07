import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';

void main() {
  group('ConversationModel ConversationType 边界', () {
    ConversationModel fromJson(Map<String, Object?> json) =>
        ConversationModel.fromJson(json);

    test('fromJson: type=2 → GROUP, type=1 → PRIVATE', () {
      expect(
        fromJson({'conversationId': 'g', 'userId': 1, 'type': 2}).type,
        ConversationType.GROUP,
      );
      expect(
        fromJson({'conversationId': 'p', 'userId': 1, 'type': 1}).type,
        ConversationType.PRIVATE,
      );
    });

    test('fromJson: type=0(UNKNOWN 哑值) → CONVERSATION_TYPE_UNKNOWN', () {
      // valueOf(0) 在 proto 中返回合法的 CONVERSATION_TYPE_UNKNOWN(非空),
      // 因此 ?? PRIVATE 兜底对 0 不生效 —— 哑值如实映射而非回落。
      expect(
        fromJson({'conversationId': 'u', 'userId': 1, 'type': 0}).type,
        ConversationType.CONVERSATION_TYPE_UNKNOWN,
      );
    });

    test('fromJson: 未知整型(3) 回落 PRIVATE', () {
      expect(
        fromJson({'conversationId': 'x', 'userId': 1, 'type': 3}).type,
        ConversationType.PRIVATE,
      );
    });

    test('fromJson: 缺省 type 视为 0 → CONVERSATION_TYPE_UNKNOWN', () {
      // 缺省时 as int? ?? 0 得到 0,valueOf(0)=CONVERSATION_TYPE_UNKNOWN。
      expect(
        fromJson({'conversationId': 'n', 'userId': 1}).type,
        ConversationType.CONVERSATION_TYPE_UNKNOWN,
      );
    });

    test('toJson / fromJson 往返 type 值一致', () {
      const model = ConversationModel(
        conversationId: 'r',
        userId: 1,
        type: ConversationType.GROUP,
      );
      final back = ConversationModel.fromJson(model.toJson());
      expect(back.type, ConversationType.GROUP);
      expect(back.toJson()['type'], ConversationType.GROUP.value);
    });

    test('ConversationType.valueOf: 越界返回 null 驱动回落', () {
      expect(ConversationType.valueOf(3), equals(null));
      expect(ConversationType.valueOf(-1), equals(null));
      expect(
        ConversationType.valueOf(0),
        ConversationType.CONVERSATION_TYPE_UNKNOWN,
      );
    });
  });

  group('ConversationModel 值相等 (缺陷 C-4 tile 级订阅判等)', () {
    ConversationModel m({
      String id = 'c1',
      int unread = 0,
      String? name = 'Alice',
      String? preview = 'hi',
      int updatedAt = 1000,
    }) =>
        ConversationModel(
          conversationId: id,
          userId: 42,
          type: ConversationType.PRIVATE,
          name: name,
          lastMessagePreview: preview,
          lastUpdatedAt: updatedAt,
          unreadCount: unread,
        );

    test('字段全等的两个独立实例应 == 且 hashCode 一致', () {
      // 列表 state 每次重发都重建 model 实例,tile 级订阅依赖值相等判等。
      final a = m();
      final b = m();
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(identical(a, b), isFalse, reason: '前置:两者非同一实例');
    });

    test('任一展示字段不同应 != (unread/name/preview/updatedAt)', () {
      final base = m();
      expect(base, isNot(equals(m(unread: 1))));
      expect(base, isNot(equals(m(name: 'Bob'))));
      expect(base, isNot(equals(m(preview: 'hello'))));
      expect(base, isNot(equals(m(updatedAt: 2000))));
    });

    test('id 不同即 != (不同会话不误判相等)', () {
      expect(m(), isNot(equals(m(id: 'c2'))));
    });

    test('与 null / 其他类型比较应 !=', () {
      expect(m(), isNot(equals(null)));
      expect(m(), isNot(equals('c1')));
    });
  });
}
