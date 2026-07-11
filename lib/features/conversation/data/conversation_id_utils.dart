/// 会话 ID 解析与构造工具。
///
/// 服务端生成的单聊会话 ID 格式为 `private:<uidA>:<uidB>`（按 uid 升序），
/// 历史实现也兼容 `uid1_uid2` 格式。本工具统一处理这两种格式，避免
/// 客户端各处分发 `split('_')` 导致解析失败。
class ConversationIdUtils {
  const ConversationIdUtils._();

  /// 从单聊会话 ID 中提取对方 UID。
  ///
  /// 支持 `private:uid1:uid2` 与 `uid1_uid2` 两种格式；只识别其中两个整数 token。
  /// 返回 `null` 表示不是可识别的单聊格式（例如群聊 `group:<gid>`）。
  static int? extractPeerUid(String conversationId, int currentUserId) {
    final uids = _extractUids(conversationId);
    if (uids.length != 2) return null;
    final a = uids[0];
    final b = uids[1];
    return a == currentUserId ? b : a;
  }

  /// 是否为单聊会话 ID。
  static bool isPrivate(String conversationId) {
    return _extractUids(conversationId).length == 2;
  }

  /// 是否为群聊会话 ID。
  ///
  /// 群聊 ID 既可能是 `group:<gid>` 前缀（含两个数字 token 时旧的
  /// `isPrivate` 会误判为单聊），也可能是服务端下发的 UUID（无可解析整数
  /// token，`isPrivate` 已返回 false）。这里优先按 `group:` 前缀判定，
  /// 再回退到"非单聊"，覆盖 [isPrivate] 漏判的 `group:123:456` 形态。
  static bool isGroup(String conversationId) {
    if (conversationId.toLowerCase().startsWith('group:')) return true;
    return !isPrivate(conversationId);
  }

  /// 构造单聊会话 ID。
  ///
  /// 与后端约定：`private:<uidA>:<uidB>`，其中 uidA < uidB。
  static String buildPrivateConversationId(int uidA, int uidB) {
    final a = uidA < uidB ? uidA : uidB;
    final b = uidA < uidB ? uidB : uidA;
    return 'private:$a:$b';
  }

  static List<int> _extractUids(String conversationId) {
    final tokens = conversationId.split(RegExp(r'[:_\s]+'));
    final result = <int>[];
    for (final token in tokens) {
      final uid = int.tryParse(token);
      if (uid != null) result.add(uid);
    }
    return result;
  }
}
