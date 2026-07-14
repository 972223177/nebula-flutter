import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/local/daos/user_info_dao.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 用户信息获取的统一入口（N2）。
///
/// 三层策略：local-first + TTL 刷新 + 批量聚合 + 写回缓存。
/// - local-first：先查 [UserInfoDao]（已落地：自己/群成员/好友/曾解析过的 peer）
/// - TTL：[UserInfoModel.updatedAt] 在 [ttl]（5 分钟）内直接返回，过期则重新拉取
/// - 批量：[resolveAll] 一次性拉取所有 miss 的 uid，避免 N 次单条 `userBatchGet`
/// - 写回：网络结果 [UserInfoDao.upsertBatch] 落库，使 [UserInfoDao] 成为用户资料 SSOT
///
/// 收敛点：
/// - [resolve]/[refresh] 用于单 uid（会话 push 解析对方名、打开会话/资料页刷新）
/// - [resolveAll] 用于"已知一批 uid"的场景（会话列表同步，一次 RPC 覆盖全部 peer）
///
/// 由此消除原 `_resolvePeerName` / `ChatMessageSender` 中"每条会话各发一次
/// 单条 `userBatchGet`"的问题（N2：用户信息无去重缓存 + 单条查网络）。
class UserInfoService {
  static final _log = const NebulaLogger('UserInfoService');

  /// 缓存新鲜度阈值：超过则视为过期并重新拉取。
  static const ttl = Duration(minutes: 5);

  final GrpcCodec _codec;
  final UserInfoDao _userInfoDao;
  final ServerClock _clock;

  /// in-flight 去重：同 uid 并发只发 1 次网络。
  final Map<int, Future<UserInfoModel?>> _inflight = {};

  UserInfoService({
    required this._codec,
    required this._userInfoDao,
    required this._clock,
  });

  /// 取单个用户信息（local-first + TTL + 网络）。
  ///
  /// 返回 null 表示本地与网络都没有该 uid 的资料。
  Future<UserInfoModel?> resolve(int uid) async {
    final local = await _userInfoDao.findByUid(uid);
    if (local != null && !_isExpired(local)) return local;
    return _fetchOne(uid);
  }

  /// 强制刷新（打开会话/资料页时调用，绕过 TTL）。
  Future<UserInfoModel?> refresh(int uid) => _fetchOne(uid);

  /// 批量取（一次网络请求覆盖所有 miss 的 uid）。
  ///
  /// 返回命中 + 拉取到的 [UserInfoModel] 映射（uid → model）。
  /// 仅 friend 表有、[UserInfoDao] 没有的 uid 不会出现在结果中。
  Future<Map<int, UserInfoModel>> resolveAll(List<int> uids) async {
    final seen = <int>{};
    final localMap = <int, UserInfoModel>{};
    final misses = <int>[];
    for (final uid in uids) {
      if (!seen.add(uid)) continue;
      final local = await _userInfoDao.findByUid(uid);
      if (local != null && !_isExpired(local)) {
        localMap[uid] = local;
      } else {
        misses.add(uid);
      }
    }
    if (misses.isNotEmpty) {
      try {
        localMap.addAll(await _doFetch(misses));
      } catch (e) {
        _log.warning('批量拉取用户信息失败(忽略): $e');
      }
    }
    return localMap;
  }

  bool _isExpired(UserInfoModel m) =>
      _clock.nowMs() - m.updatedAt > ttl.inMilliseconds;

  Future<UserInfoModel?> _fetchOne(int uid) {
    final existing = _inflight[uid];
    if (existing != null) return existing;
    final f = _doFetch([uid]).then((m) {
      _inflight.remove(uid);
      return m[uid];
    }).catchError((Object e) {
      _inflight.remove(uid);
      _log.warning('拉取用户信息失败 uid=$uid: $e');
      return null;
    });
    _inflight[uid] = f;
    return f;
  }

  Future<Map<int, UserInfoModel>> _doFetch(List<int> uids) async {
    final resp = await _codec.sendRequest<BatchIdRequest, BatchGetUserResp>(
      method: ApiMethods.userBatchGet,
      request: BatchIdRequest(uids: uids.map((u) => Int64(u)).toList()),
      fromBuffer: BatchGetUserResp.fromBuffer,
    );
    final now = _clock.nowMs();
    final models = [
      for (final u in resp.users)
        UserInfoModel(
          uid: u.uid.toInt(),
          username: u.username,
          displayName: u.displayName.isEmpty ? null : u.displayName,
          avatarUrl: u.avatarUrl.isEmpty ? null : u.avatarUrl,
          updatedAt: now,
        )
    ];
    if (models.isNotEmpty) await _userInfoDao.upsertBatch(models);
    return {for (final m in models) m.uid: m};
  }
}

/// Riverpod Provider：[UserInfoService] 单例。
///
/// 依赖 [grpcCodecProvider] / [userInfoDaoProvider]，时间用顶层 [serverClock] 单例。
final userInfoServiceProvider = Provider<UserInfoService>((ref) {
  return UserInfoService(
    codec: ref.watch(grpcCodecProvider),
    userInfoDao: ref.watch(userInfoDaoProvider),
    clock: serverClock,
  );
});
