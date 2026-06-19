import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/grpc_codec_provider.dart';
import 'friend_repository.dart';

/// [FriendRepository] 单例 Provider。
///
/// 注入 [grpcCodecProvider]，由 gRPC 引擎统一管理连接生命周期。
final friendRepositoryProvider = Provider<FriendRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return FriendRepository(codec: codec);
});
