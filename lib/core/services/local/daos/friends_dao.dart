import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/friends_table.dart';
import 'package:nebula_flutter/core/utils/pinyin_first_char.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';

part 'friends_dao.g.dart';

/// 好友 DAO — Stream watch 是 SSOT 唯一读取入口
///
/// 三件套:watchAll / upsert / deleteById
/// 复合主键 (userId, uid) — 写入时需 userId 参数
@DriftAccessor(tables: [Friends])
class FriendsDao extends DatabaseAccessor<AppDatabase>
    with _$FriendsDaoMixin {
  FriendsDao(super.db);

  /// 订阅指定用户的好友列表(按 pinyin 升序)
  Stream<List<FriendModel>> watchAll(String userId) {
    final query = select(friends)
      ..where((f) => f.userId.equals(userId))
      ..orderBy([(f) => OrderingTerm.asc(f.pinyin)]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 写入或更新(PK 冲突覆盖)
  /// 复合主键 (userId, uid) 都需填
  Future<void> upsert(FriendModel model, {required String userId}) {
    return into(friends)
        .insertOnConflictUpdate(_toCompanion(model, userId: userId));
  }

  /// 批量 upsert(列表拉取/同步用,避免 N 次单条 IO — 性能项 B4)。
  ///
  /// 在单个事务内一次性写入,语义与 [upsert] 完全一致(只更新 companion 提供的
  /// 列,绝不丢列),仅把 N 次 IO 合并为 1 次。
  Future<void> upsertBatch(
    List<FriendModel> models, {
    required String userId,
  }) {
    return batch((b) {
      b.insertAll(
        friends,
        models.map((m) => _toCompanion(m, userId: userId)),
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  /// 删除好友
  Future<int> deleteById(int uid, {required String userId}) {
    return (delete(friends)
          ..where((f) => f.userId.equals(userId) & f.uid.equals(uid)))
        .go();
  }

  /// 按 userId + uid 查询单条好友记录。
  ///
  /// 用于 push 处理或 chat 头部展示等需要"按 uid 查找好友详情"场景,
  /// 避免跨 Notifier ref.read(state) 拿业务数据(违反 SSOT 原则)。
  /// 返回 null 表示该 uid 不在当前用户的好友列表中。
  Future<FriendModel?> findByUid(String userId, int uid) async {
    final query = select(friends)
      ..where((f) => f.userId.equals(userId) & f.uid.equals(uid))
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row == null ? null : _toModel(row);
  }

  // ── Drift Row ↔ Domain Model 转换 ──

  FriendsCompanion _toCompanion(FriendModel m, {required String userId}) {
    return FriendsCompanion(
      userId: Value(userId),
      uid: Value(m.uid),
      username: Value(m.username),
      displayName: Value(m.displayName),
      avatarUrl: Value(m.avatarUrl),
      remark: Value(m.remark),
      status: Value(m.status),
      pinyin: Value(_computePinyin(m)),
      createdAt: Value(m.createdAt),
    );
  }

  FriendModel _toModel(Friend data) {
    return FriendModel(
      uid: data.uid,
      username: data.username,
      displayName: data.displayName,
      avatarUrl: data.avatarUrl,
      remark: data.remark,
      status: data.status,
      createdAt: data.createdAt,
      pinyin: data.pinyin,
    );
  }

  // 写入时算一次真实拼音首字母（A-Z 或 '#'）并持久化，分组时直接复用，
  // 避免每次好友变更都逐条查表（性能项 B2）。结果含 memoization 缓存。
  String? _computePinyin(FriendModel m) {
    final source = m.displayName ?? m.username;
    if (source == null || source.isEmpty) return null;
    return firstPinyinChar(source);
  }
}
