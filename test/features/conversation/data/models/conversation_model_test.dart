import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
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

    test('toCompanion: type 存为整型枚举值', () {
      const model = ConversationModel(
        conversationId: 'c',
        userId: 1,
        type: ConversationType.GROUP,
      );
      expect(model.toCompanion().type.value, ConversationType.GROUP.value);
    });

    test('fromDrift: 整型 type 映射 (0→UNKNOWN哑值, 2→GROUP)', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(() => db.close());

      await db
          .into(db.conversations)
          .insert(
            const ConversationsCompanion(
              conversationId: Value('d'),
              userId: Value('1'),
              type: Value(2),
              lastUpdatedAt: Value(0),
            ),
          );
      final groupRow = await db.select(db.conversations).getSingle();
      expect(
        ConversationModel.fromDrift(groupRow).type,
        ConversationType.GROUP,
      );

      await db
          .into(db.conversations)
          .insert(
            const ConversationsCompanion(
              conversationId: Value('d0'),
              userId: Value('1'),
              type: Value(0),
              lastUpdatedAt: Value(0),
            ),
          );
      final unknownRow = await (db.select(
        db.conversations,
      )..where((t) => t.conversationId.equals('d0'))).getSingle();
      // type=0 存库后经 valueOf(0)=CONVERSATION_TYPE_UNKNOWN 如实映射,非回落。
      expect(
        ConversationModel.fromDrift(unknownRow).type,
        ConversationType.CONVERSATION_TYPE_UNKNOWN,
      );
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
}
