import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';
import 'package:drift/native.dart';

void main() {
  group('MessageModel 三件套', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('toCompanion → DAO.upsert → fromDrift 应保持字段一致', () async {
      final model = const MessageModel(
        localId: 'local-1',
        conversationId: 'conv-1',
        senderUid: 100,
        receiverUid: 200,
        content: 'hello',
        messageType: ChatContentType.TEXT,
        status: MessageStatus.sent,
        clientTs: 1000,
        serverTs: 2000,
        msgId: 42,
        seq: 1,
      );

      await db.messagesDao.upsert(model);

      final all = await db.messagesDao.watchByConversation('conv-1', userId: '100').first;
      expect(all.length, equals(1));

      final restored = all.first;
      expect(restored.localId, equals('local-1'));
      expect(restored.conversationId, equals('conv-1'));
      expect(restored.senderUid, equals(100));
      expect(restored.receiverUid, equals(200));
      expect(restored.content, equals('hello'));
      expect(restored.status, equals(MessageStatus.sent));
      expect(restored.msgId, equals(42));
      expect(restored.seq, equals(1));
      expect(restored.serverTs, equals(2000));
    });

    test('status 枚举 TypeConverter 双向转换', () {
      const converter = MessageStatusConverter();

      // toSql
      expect(converter.toSql(MessageStatus.sending), equals(0));
      expect(converter.toSql(MessageStatus.sent), equals(1));
      expect(converter.toSql(MessageStatus.delivered), equals(2));
      expect(converter.toSql(MessageStatus.read), equals(3));
      expect(converter.toSql(MessageStatus.failed), equals(4));

      // fromSql
      expect(converter.fromSql(0), equals(MessageStatus.sending));
      expect(converter.fromSql(1), equals(MessageStatus.sent));
      expect(converter.fromSql(2), equals(MessageStatus.delivered));
      expect(converter.fromSql(3), equals(MessageStatus.read));
      expect(converter.fromSql(4), equals(MessageStatus.failed));

      // 越界兜底
      expect(converter.fromSql(99), equals(MessageStatus.sending));
      expect(converter.fromSql(-1), equals(MessageStatus.sending));
    });

    test('copyWith 应不可变更新指定字段', () {
      final orig = const MessageModel(
        localId: 'local-1',
        conversationId: 'conv-1',
        senderUid: 100,
        content: 'hello',
        status: MessageStatus.sending,
        clientTs: 1000,
      );
      final updated = orig.copyWith(
        status: MessageStatus.sent,
        msgId: 42,
        seq: 1,
      );

      // 原对象未变
      expect(orig.status, equals(MessageStatus.sending));
      expect(orig.msgId, isNull);

      // 新对象更新
      expect(updated.status, equals(MessageStatus.sent));
      expect(updated.msgId, equals(42));
      expect(updated.seq, equals(1));
      expect(updated.localId, equals(orig.localId));
      expect(updated.content, equals('hello'));
    });

    test('JSON 兼容 fromJson / toJson 应往返一致', () {
      final orig = const MessageModel(
        localId: 'local-1',
        conversationId: 'conv-1',
        senderUid: 100,
        content: 'hello',
        status: MessageStatus.read,
        clientTs: 1000,
        serverTs: 2000,
      );
      final restored = MessageModel.fromJson(orig.toJson());
      expect(restored.localId, equals(orig.localId));
      expect(restored.conversationId, equals(orig.conversationId));
      expect(restored.senderUid, equals(orig.senderUid));
      expect(restored.content, equals(orig.content));
      expect(restored.status, equals(MessageStatus.read));
      expect(restored.clientTs, equals(orig.clientTs));
      expect(restored.serverTs, equals(orig.serverTs));
    });
  });
}
