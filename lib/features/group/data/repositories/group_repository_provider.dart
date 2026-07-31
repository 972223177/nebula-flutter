import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/features/group/data/repositories/group_repository.dart';

/// GroupRepository 的 Riverpod Provider。
final groupRepositoryProvider = Provider<GroupRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return GroupRepository(codec: codec);
});
