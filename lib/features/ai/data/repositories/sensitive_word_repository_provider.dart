import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/grpc_codec_provider.dart';
import 'sensitive_word_repository.dart';

/// SensitiveWordRepository Provider。
final sensitiveWordRepositoryProvider = Provider<SensitiveWordRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return SensitiveWordRepository(codec: codec);
});
