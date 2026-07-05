import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/grpc_codec_provider.dart';
import '../data/repositories/settings_repository.dart';

/// SettingsRepository Provider。
final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return SettingsRepository(codec: codec);
});
