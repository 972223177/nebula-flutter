import 'package:nebula_flutter/core/services/local/daos/assistant_personas_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_session_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_sessions_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/character_role_repo.dart';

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
/// 移除双源 cache，所有操作直接走 DAO（DB 即 SSOT）。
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

  static final _log = const AiSmartReplyLog('AssistantSessionRepo');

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

  /// 加载全部可用 persona：内置全局共享（user_id='0'）+ 当前用户自定义（user_id=userId）。
  ///
  /// 内置人格由 [seedBuiltinPersonas] 写入 user_id='0'（全局共享，与旧 SP 内置角色语义一致），
  /// 当前用户自定义人格写入 user_id=userId（隔离）。真机登录后 userId != '0'，
  /// 仅查 userId 会丢失内置人格 → "人格加载失败"。故此处合并两份并按 sortOrder 排序去重。
  Future<List<AssistantPersona>> loadPersonas() async {
    final builtinRows = await _personasDao.getAll('0');
    final customRows = userId == '0'
        ? const <AssistantPersonaRow>[]
        : await _personasDao.getAll(userId);
    final merged = <String, AssistantPersonaRow>{
      for (final r in builtinRows) r.id: r,
      for (final r in customRows) r.id: r,
    }.values.toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _log.info(
      'loadPersonas: userId=$userId builtin=${builtinRows.length} '
      'custom=${customRows.length} merged=${merged.length}',
    );
    return _rowsToPersonas(merged);
  }

  Future<void> upsertPersona(AssistantPersona persona) =>
      _personasDao.upsert(_personaToRow(persona));

  Future<void> deletePersona(String personaId) =>
      _personasDao.deleteById(userId, personaId);

  Future<void> deleteAllPersonas() => _personasDao.deleteAll(userId);

  /// 内置人格播种（T10 全量迁移用）。
  ///
  /// 把 [CharacterRoleRepo.builtins] 的 5 个内置语气角色映射为
  /// [AssistantPersona] 写入 Drift，[user_id] 固定为 `'0'`（全局共享，
  /// 与旧 SP 内置角色语义一致）。每个 persona 沿用旧 `CharacterRole.id`
  /// 保证升级后 currentCharacter 选择不漂。
  ///
  /// 幂等：仅当 `user_id='0'` 的 persona 为空时播种，避免重跑重复插入。
  Future<void> seedBuiltinPersonas() async {
    final existing = await _personasDao.getAll('0');
    // 升级式播种：内置 persona 内容（systemPrompt/avatarEmoji/name/描述等）变更
    // 时覆盖更新，避免已登录用户的 Drift 里旧数据永不生效（需清 DB/重装才能
    // 拿到新版）。比对 key = systemPrompt + avatarEmoji；无差异才 skip，有差异
    // upsert 覆盖。
    //
    // 2026-09-01：avatarEmoji 纳入比对——早期版本播种的内置人格未写 icon
    // （avatarEmoji=''）而 prompt 未变，旧逻辑 skip 导致会话列表 tile 头像
    // 恒空（用户实测）。纳入比对后存量空 emoji 自动修复。
    final existingById = {for (final r in existing) r.id: r};
    final allSame = CharacterRoleRepo.builtins.every((role) {
      final old = existingById[role.id];
      return old != null &&
          old.systemPrompt == role.systemPrompt &&
          old.avatarEmoji == role.icon;
    });
    if (existing.isNotEmpty && allSame) {
      _log.info('seedBuiltinPersonas: skip (builtin 内容未变更, count=${existing.length})');
      return;
    }
    _log.info(
      'seedBuiltinPersonas: $existing(==${existing.isEmpty ? '空，全量播种' : '内容有变，覆盖更新'}) '
      'count=${CharacterRoleRepo.builtins.length}',
    );
    _log.info(
      'seedBuiltinPersonas: start userId=$userId count=${CharacterRoleRepo.builtins.length}',
    );
    for (var i = 0; i < CharacterRoleRepo.builtins.length; i++) {
      final role = CharacterRoleRepo.builtins[i];
      final persona = AssistantPersona(
        id: role.id,
        userId: '0',
        name: role.name,
        description: role.description,
        systemPrompt: role.systemPrompt,
        avatarEmoji: role.icon,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        isBuiltin: true,
        sortOrder: i,
        maxTokens: role.maxTokens,
      );
      await _personasDao.upsert(_personaToRow(persona));
    }
    _log.info('seedBuiltinPersonas: done (seeded ${CharacterRoleRepo.builtins.length})');
  }

  /// 确保当前用户存在至少一个 default session（personaId=''）。
  ///
  /// 用于 Notifier 初始化时拿到主会话 id；无则创建一个。返回该 session id。
  Future<String> ensureDefaultSession() async {
    final sessions = await _sessionsDao.getAll(userId);
    final existing = sessions.where((r) => r.personaId.isEmpty);
    if (existing.isNotEmpty) return existing.first.id;
    final session = AssistantSession.create(userId: userId, title: '默认会话');
    await _sessionsDao.upsert(_sessionToRow(session));
    return session.id;
  }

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
  Future<void> appendMessages(List<AssistantSessionMessage> messages) {
    // 摘要消息（ContextCompressor._softCompress 设计，sessionId=''，注释声明
    // "落库时由 AssistantSessionRepo 强制覆写为当前 userId/sessionId"）需覆写。
    // 从 batch 中已存在的真实 sessionId 推断 fallback：recentMessages 均带真实
    // sessionId（同一会话），summary 与其同批落库。
    final fallback = messages
        .map((m) => m.sessionId)
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    return _messagesDao.upsertBatch(
      messages
          .map((m) => _messageToRow(
                m,
                sessionIdOverride: m.sessionId.isEmpty ? fallback : null,
              ))
          .toList(),
    );
  }

  Future<void> deleteMessage(String id) => _messagesDao.deleteById(userId, id);

  Future<void> deleteAllMessages(String sessionId) =>
      _messagesDao.deleteAll(userId, sessionId);

  /// 清空指定会话的全部消息（用于「清空历史」）。
  Future<void> clearSession(String sessionId) =>
      _messagesDao.deleteAll(userId, sessionId);

  /// 批量覆盖写入会话消息（用于历史压缩后整体落盘）。
  ///
  /// 采用「删旧 + 批量插」的事务语义：先删除该会话全部消息，再批量插入
  /// [messages]，保证压缩后的窗口与 DB 完全一致（无孤儿残留）。
  Future<void> saveAll(
    String sessionId,
    List<AssistantSessionMessage> messages,
  ) async {
    await _messagesDao.deleteAll(userId, sessionId);
    if (messages.isNotEmpty) {
      await _messagesDao.upsertBatch(messages.map(_messageToRow).toList());
    }
  }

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
        maxTokens: row.maxTokens as int,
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
        maxTokens: p.maxTokens,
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

  AssistantSessionMessageRow _messageToRow(
    AssistantSessionMessage m, {
    String? sessionIdOverride,
  }) =>
      AssistantSessionMessageRow(
        id: m.id,
        // 注入当前账号 userId 实现隔离；缺失则编译报错（不允许无 userId 落库）
        userId: userId,
        // 摘要消息（_softCompress）sessionId 为空，由调用方传入真实 sessionId 覆写，
        // 否则用消息自带值（普通消息均带真实 sessionId）。Drift 列要求 sessionId
        // 非空（>=1 字符），空值会抛 InvalidDataException。
        sessionId: sessionIdOverride ?? m.sessionId,
        role: m.role.name,
        content: m.content,
        createdAt: m.createdAt,
        tokenCount: m.tokenCount,
      );
}
