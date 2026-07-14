// Phase 8 全部 Provider 合并注册入口（08-08）。
//
// Provider 懒加载：import 本文件即完成全部 Phase 8 Provider 注册（无重复定义）。
// 各 Provider 的真实定义分布在下列文件中，签名与 08-04/08-05/08-07 一致：
// - model_provider.dart           → modelProviderProvider / modelDownloadNotifierProvider(family)
// - ../data/repositories/model_scanner.dart → modelScannerProvider / modelScanNotifierProvider
// - ../../../core/services/llm/llm_providers.dart → modelManagerProvider /
//   modelStorageRepositoryProvider / modelSetupNotifierProvider / platformCapabilityDetectorProvider
export 'model_provider.dart';
export '../data/repositories/model_scanner.dart';
export '../../../core/services/llm/llm_providers.dart';
