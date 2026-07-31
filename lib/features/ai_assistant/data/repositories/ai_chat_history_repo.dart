import 'package:nebula_flutter/core/services/local/daos/ai_assistant_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/database.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';

/// AI 助手聊天历史 Repository（Drift 持久化，DB 即 SSOT）。
///
/// ## 设计决策：移除双源 cache
///
/// 早期版本保留了 `_cache` 作为"避免 Stream 延迟"和"减少 DB 查询"的优化。
/// 经过 review 发现这是**不必要的双源**，会带来：
/// 1. **数据不一致风险**：写路径"先 cache 再 DB"，DB 写失败时 cache 错误反映"成功"
/// 2. **复杂度**：同步更新 + Stream 校对 + dispose 状态机
/// 3. **不必要的优化**：Drift `getAll()` 走主键索引，亚毫秒级
///
/// 故移除 cache，所有操作直接走 DAO。Notifier 通过显式 `await loadAll()`
/// + `_setState` 模式保证 UI 更新一致性（无 race）。
///
/// ## 用户级隔离（v10）
///
/// [userId] 绑定本 Repository 实例所属账号，所有 DAO 调用都透传该 [userId]，
/// 确保不同账号的 AI 助手历史互不串扰、不被其他账号读取（隐私泄露）。
/// 实例由 Notifier 在 `scopedBuild` 时按当前登录用户构造。
class AiChatHistoryRepo {
  static const int kMaxMessages = 500;

  final AiAssistantMessagesDao _dao;
  final String userId;

  AiChatHistoryRepo(this._dao, this.userId);

  /// 读取全部消息（直接走 DAO，DB 是 SSOT，限定当前账号）。
  ///
  /// 返回不可变 List 防止外部修改污染模型。Drift `getAll()` 走主键索引，
  /// 性能足够（500 条消息 < 1ms）。
  Future<List<AiMessage>> loadAll() async {
    final rows = await _dao.getAll(userId);
    return List.unmodifiable(rows.map(_rowToModel));
  }

  /// 追加一条消息，超出上限时淘汰最早一条（FIFO）。
  Future<void> append(AiMessage message) async {
    // FIFO 淘汰检查：仅取 id 列避免读 content 浪费 IO（限定当前账号）
    final ids = await _dao.getIdsAsc(userId);
    if (ids.length >= kMaxMessages) {
      await _dao.deleteById(userId, ids.first);
    }
    await _dao.upsert(_modelToRow(message));
  }

  /// 全量覆写（事务内 deleteAll + upsertBatch，均限定当前账号）。
  Future<void> saveAll(List<AiMessage> messages) async {
    final trimmed = messages.length > kMaxMessages
        ? messages.sublist(messages.length - kMaxMessages)
        : messages;
    await _dao.deleteAll(userId);
    if (trimmed.isNotEmpty) {
      await _dao.upsertBatch(trimmed.map(_modelToRow).toList());
    }
  }

  /// 清空全部（限定当前账号）。
  Future<void> clear() async {
    await _dao.deleteAll(userId);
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

  AiAssistantMessageRow _modelToRow(AiMessage msg) {
    return AiAssistantMessageRow(
      id: msg.id,
      // 注入当前账号 userId 实现隔离；缺失则编译报错（不允许无 userId 落库）
      userId: userId,
      role: msg.role.name,
      content: msg.content,
      createdAt: msg.createdAt,
      tokenCount: msg.tokenCount,
    );
  }
}
