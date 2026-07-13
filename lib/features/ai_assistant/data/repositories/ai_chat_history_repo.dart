import 'dart:async';

import 'package:nebula_flutter/core/services/local/daos/ai_assistant_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ai_message.dart';

/// AI 助手聊天历史 Repository（Drift 持久化，H1 修复后）。
///
/// ## 设计：Drift 持久化（替代 SharedPreferences 全量序列化）
///
/// review 报告 H1 的 IO 热点（每次 sendMessage 都全表 decode/encode）通过
/// 将消息迁到 [AiAssistantMessagesDao]（Drift row-level IO）解决：
///
/// - **append()**：单条 INSERT，无全表 decode/encode
/// - **loadAll()**：从 in-memory cache 读取（Stream 自动同步）
/// - **saveAll()**：事务内批量 INSERT
/// - **Stream**：[watchAll] 自动推 UI，无需手动 refresh
///
/// in-memory cache 通过 [AiAssistantMessagesDao.watchAll] 同步，避免页面
/// 重复查询数据库。`_disposed` 时取消订阅并清空 cache。
///
/// ## 共享 SP 仅作占位
///
/// `init(SharedPreferences)` 接口保留以兼容既有调用点。当前实现不写 SP。
class AiChatHistoryRepo {
  static const int kMaxMessages = 500;

  final AiAssistantMessagesDao _dao;

  /// 内存 cache，与 Drift DB 保持同步（通过 [watchAll] subscription）。
  final List<AiMessage> _cache = [];

  StreamSubscription<List<AiAssistantMessageRow>>? _watchSub;
  bool _disposed = false;

  AiChatHistoryRepo(this._dao) {
    _watchSub = _dao.watchAll().listen((rows) {
      if (_disposed) return;
      _cache
        ..clear()
        ..addAll(rows.map(_rowToModel));
    });
  }

  /// 当前是否已被 dispose（用于忽略延迟到达的 Stream 事件）。
  bool get isDisposed => _disposed;

  /// 读取全部消息（返回浅拷贝防止外部修改污染内部状态）。
  ///
  /// 在 cache 未填充时（首次加载），同步走 [AiAssistantMessagesDao.getAll]
  /// 一次回填。其他时间直接返回 cache 浅拷贝。
  Future<List<AiMessage>> loadAll() async {
    if (_cache.isEmpty) {
      final rows = await _dao.getAll();
      _cache
        ..clear()
        ..addAll(rows.map(_rowToModel));
    }
    return List.unmodifiable(_cache);
  }

  /// 追加一条消息，超出上限时淘汰最早一条（FIFO）。
  Future<void> append(AiMessage message) async {
    if (_cache.length >= kMaxMessages) {
      // FIFO：先淘汰最旧
      await _dao.deleteById(_cache.first.id);
    }
    await _dao.upsert(_modelToRow(message));
  }

  /// 全量覆写（事务内批量 upsert）。
  Future<void> saveAll(List<AiMessage> messages) async {
    final trimmed = messages.length > kMaxMessages
        ? messages.sublist(messages.length - kMaxMessages)
        : messages;
    await _dao.deleteAll();
    if (trimmed.isNotEmpty) {
      await _dao.upsertBatch(trimmed.map(_modelToRow).toList());
    }
  }

  /// 清空全部。
  Future<void> clear() async {
    await _dao.deleteAll();
  }

  /// 初始化接口保留（no-op）：历史已由 Drift 持久化。
  ///
  /// 保留签名以与 [AiAssistantNotifier] 既有调用点兼容。
  /// 如未来需要云同步，可在此处恢复连接。
  Future<void> init(SharedPreferences prefs) async {
    // 不再持久化到 SharedPreferences。
    prefs; // 占位以保留参数；未来扩展时使用（如用户级 settings）。
  }

  /// 释放资源：取消 Stream 订阅、清空 cache、标记 disposed。
  void dispose() {
    _disposed = true;
    _watchSub?.cancel();
    _watchSub = null;
    _cache.clear();
  }

  // ── 模型 ↔ Row 转换 ──

  static AiMessage _rowToModel(AiAssistantMessageRow row) {
    return AiMessage(
      id: row.id,
      role: AiMessageRole.values.firstWhere(
        (r) => r.name == row.role,
        orElse: () => AiMessageRole.user,
      ),
      content: row.content,
      createdAt: row.createdAt,
      tokenCount: row.tokenCount,
    );
  }

  static AiAssistantMessageRow _modelToRow(AiMessage msg) {
    return AiAssistantMessageRow(
      id: msg.id,
      role: msg.role.name,
      content: msg.content,
      createdAt: msg.createdAt,
      tokenCount: msg.tokenCount,
    );
  }
}
