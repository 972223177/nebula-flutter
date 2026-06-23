import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/grpc_codec_provider.dart';
import 'group_repository.dart';

/// GroupRepository 的 Riverpod Provider。
final groupRepositoryProvider = Provider<GroupRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return GroupRepository(codec: codec);
});
