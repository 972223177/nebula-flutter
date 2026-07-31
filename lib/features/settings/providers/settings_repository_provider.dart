import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/features/settings/data/repositories/settings_repository.dart';

/// SettingsRepository Provider。
final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return SettingsRepository(codec: codec);
});
