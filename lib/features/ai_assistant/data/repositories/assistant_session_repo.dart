import 'package:nebula_flutter/core/services/local/daos/assistant_personas_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_session_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_sessions_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';

import '../models/assistant_session_model.dart';

/// 会话消息持久化抽象（可测性接缝）。
///
/// 与 [ExternalServiceGateway] 同模式：[AssistantService] 只依赖本接口，
/// 测试可用内存 Fake 替换 [AssistantSessionRepo] 而无需构造 DAO / 数据库。
abstract class AssistantSessionStore {
  /// 按会话加载全部消息（时间升序）。
  Future<List<AssistantSessionMessage>> loadMessages(String sessionId);

  /// 追加单条消息。
  Future<void> appendMessage(AssistantSessionMessage message);

  /// 批量追加消息。
  Future<void> appendMessages(List<AssistantSessionMessage> messages);
}

/// AI 助手会话 Repository（Drift 持久化，DB 即 SSOT）。
///
/// ## 设计决策：单源 DB
///
/// 同 [AiChatHistoryRepo]：移除双源 cache，所有操作直接走 DAO。
/// Notifier 通过 `ref.watch(assistantSessionsDaoProvider).watchAll(userId)` 订阅
/// Stream 推 UI，无需手动 loadAll。
///
/// ## 用户级隔离
///
/// [userId] 绑定本 Repository 实例所属账号，所有 DAO 调用都透传该 [userId]，
/// 确保不同账号的会话/人格/消息互不串扰（隐私泄露）。实例由 Notifier 按当前
/// 登录用户构造。这是持久化 SSOT；T8 的 [InSessionMemoryStore] 不在本 Repo 内直写 DB。
class AssistantSessionRepo implements AssistantSessionStore {
  final AssistantSessionsDao _sessionsDao;
  final AssistantPersonasDao _personasDao;
  final AssistantSessionMessagesDao _messagesDao;
  final String userId;

  AssistantSessionRepo(
    this._sessionsDao,
    this._personasDao,
    this._messagesDao,
    this.userId,
  );

  // ── 会话 ──

  Stream<List<AssistantSession>> watchSessions() =>
      _sessionsDao.watchAll(userId).map(_rowsToSessions);

  Future<List<AssistantSession>> loadSessions() async =>
      _rowsToSessions(await _sessionsDao.getAll(userId));

  Future<void> upsertSession(AssistantSession session) =>
      _sessionsDao.upsert(_sessionToRow(session));

  Future<void> deleteSession(String sessionId) =>
      _sessionsDao.deleteById(userId, sessionId);

  Future<void> deleteAllSessions() => _sessionsDao.deleteAll(userId);

  // ── 人格 ──

  Stream<List<AssistantPersona>> watchPersonas() =>
      _personasDao.watchAll(userId).map(_rowsToPersonas);

  Future<List<AssistantPersona>> loadPersonas() async =>
      _rowsToPersonas(await _personasDao.getAll(userId));

  Future<void> upsertPersona(AssistantPersona persona) =>
      _personasDao.upsert(_personaToRow(persona));

  Future<void> deletePersona(String personaId) =>
      _personasDao.deleteById(userId, personaId);

  Future<void> deleteAllPersonas() => _personasDao.deleteAll(userId);

  // ── 会话消息（SSOT 落盘入口，T8 MemoryStore 经此写） ──

  Stream<List<AssistantSessionMessage>> watchMessages(String sessionId) =>
      _messagesDao.watchAll(userId, sessionId).map(_rowsToMessages);

  @override
  Future<List<AssistantSessionMessage>> loadMessages(String sessionId) async =>
      _rowsToMessages(await _messagesDao.getAll(userId, sessionId));

  @override
  Future<void> appendMessage(AssistantSessionMessage message) =>
      _messagesDao.upsert(_messageToRow(message));

  @override
  Future<void> appendMessages(List<AssistantSessionMessage> messages) =>
      _messagesDao.upsertBatch(messages.map(_messageToRow).toList());

  Future<void> deleteMessage(String id) => _messagesDao.deleteById(userId, id);

  Future<void> deleteAllMessages(String sessionId) =>
      _messagesDao.deleteAll(userId, sessionId);

  // ── 模型 ↔ Row 转换 ──

  List<AssistantSession> _rowsToSessions(List<dynamic> rows) =>
      rows.map((r) => _sessionFromRow(r as dynamic)).toList();

  AssistantSession _sessionFromRow(dynamic row) => AssistantSession(
        id: row.id as String,
        userId: row.userId as String,
        personaId: row.personaId as String,
        title: row.title as String,
        createdAt: row.createdAt as int,
        updatedAt: row.updatedAt as int,
        isArchived: row.isArchived as bool,
      );

  AssistantSessionRow _sessionToRow(AssistantSession s) => AssistantSessionRow(
        id: s.id,
        userId: s.userId,
        personaId: s.personaId,
        title: s.title,
        createdAt: s.createdAt,
        updatedAt: s.updatedAt,
        isArchived: s.isArchived,
      );

  List<AssistantPersona> _rowsToPersonas(List<dynamic> rows) =>
      rows.map((r) => _personaFromRow(r as dynamic)).toList();

  AssistantPersona _personaFromRow(dynamic row) => AssistantPersona(
        id: row.id as String,
        userId: row.userId as String,
        name: row.name as String,
        description: row.description as String,
        systemPrompt: row.systemPrompt as String,
        avatarEmoji: row.avatarEmoji as String,
        createdAt: row.createdAt as int,
        isBuiltin: row.isBuiltin as bool,
        sortOrder: row.sortOrder as int,
      );

  AssistantPersonaRow _personaToRow(AssistantPersona p) => AssistantPersonaRow(
        id: p.id,
        userId: p.userId,
        name: p.name,
        description: p.description,
        systemPrompt: p.systemPrompt,
        avatarEmoji: p.avatarEmoji,
        createdAt: p.createdAt,
        isBuiltin: p.isBuiltin,
        sortOrder: p.sortOrder,
      );

  List<AssistantSessionMessage> _rowsToMessages(List<dynamic> rows) =>
      rows.map((r) => _messageFromRow(r as dynamic)).toList();

  AssistantSessionMessage _messageFromRow(dynamic row) => AssistantSessionMessage(
        id: row.id as String,
        userId: row.userId as String,
        sessionId: row.sessionId as String,
        role: AssistantMessageRole.values.firstWhere(
          (r) => r.name == (row.role as String),
          orElse: () => AssistantMessageRole.user,
        ),
        content: row.content as String,
        createdAt: row.createdAt as int,
        tokenCount: row.tokenCount as int,
      );

  AssistantSessionMessageRow _messageToRow(AssistantSessionMessage m) =>
      AssistantSessionMessageRow(
        id: m.id,
        // 注入当前账号 userId 实现隔离；缺失则编译报错（不允许无 userId 落库）
        userId: userId,
        sessionId: m.sessionId,
        role: m.role.name,
        content: m.content,
        createdAt: m.createdAt,
        tokenCount: m.tokenCount,
      );
}
