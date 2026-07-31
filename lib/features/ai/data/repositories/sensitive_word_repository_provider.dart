import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/features/ai/data/repositories/sensitive_word_repository.dart';

/// SensitiveWordRepository Provider。
final sensitiveWordRepositoryProvider = Provider<SensitiveWordRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return SensitiveWordRepository(codec: codec);
});
