import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';

import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';

/// 验证 `ConversationsDao._toModel` 的 type 映射（2026-08-15 从
/// `ConversationModel.fromDrift` 下沉到 DAO 层后，正确性由 DAO 测试承接）。
///
/// 行为契约：
/// - type 整型枚举值经 `ConversationType.valueOf` 映射（2→GROUP）
/// - type=0 存库后 valueOf(0)=CONVERSATION_TYPE_UNKNOWN 如实映射，非回落
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('upsert+watch 整型 type 映射 (2→GROUP)', () async {
    await db
        .into(db.conversations)
        .insert(const ConversationsCompanion(
          conversationId: Value('c'),
          userId: Value('1'),
          type: Value(2),
          lastUpdatedAt: Value(0),
        ));
    final all = await db.conversationsDao.watchAll('1').first;
    expect(all.single.type, ConversationType.GROUP);
  });

  test('type=0 存库经 valueOf(0) 如实映射为 UNKNOWN（非回落）', () async {
    await db
        .into(db.conversations)
        .insert(const ConversationsCompanion(
          conversationId: Value('c0'),
          userId: Value('1'),
          type: Value(0),
          lastUpdatedAt: Value(0),
        ));
    final all = await db.conversationsDao.watchAll('1').first;
    expect(all.single.type, ConversationType.CONVERSATION_TYPE_UNKNOWN);
  });
}
