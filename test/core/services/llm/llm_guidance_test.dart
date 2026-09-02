import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_guidance.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show LlmUnavailableReason;

void main() {
  group('llmGuidanceFor reason → 引导目标（本地/云端正交）', () {
    test('本地维度（模型未选/未下载/加载/扫描失败）应 归到 localModelSetup', () {
      for (final r in [
        LlmUnavailableReason.noModelSelected,
        LlmUnavailableReason.notDownloaded,
        LlmUnavailableReason.loadError,
        LlmUnavailableReason.scanFailed,
      ]) {
        expect(llmGuidanceFor(r), LlmGuidanceTarget.localModelSetup,
            reason: '$r 应引导去模型设置');
      }
    });

    test('云端维度（未配 Provider/key/endpoint 缺失）应 归到 cloudProviderSetup', () {
      for (final r in [
        LlmUnavailableReason.noProviderConfigured,
        LlmUnavailableReason.noApiKey,
        LlmUnavailableReason.invalidEndpoint,
      ]) {
        expect(llmGuidanceFor(r), LlmGuidanceTarget.cloudProviderSetup,
            reason: '$r 应引导去 AI 服务');
      }
    });

    test('其余（内存/配额/网络/能力未落地）应 归到 none（非可导航缺口）', () {
      for (final r in [
        LlmUnavailableReason.insufficientMemory,
        LlmUnavailableReason.quotaExceeded,
        LlmUnavailableReason.networkUnavailable,
        LlmUnavailableReason.notImplemented,
      ]) {
        expect(llmGuidanceFor(r), LlmGuidanceTarget.none,
            reason: '$r 无配置导航引导');
      }
    });
  });
}
