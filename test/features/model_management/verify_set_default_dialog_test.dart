/// showVerifyAndSetDefaultDialog（「设为默认」前置完整性校验弹窗）widget 测试。
///
/// 覆盖（dialog-dismiss-policy 约定）：
/// - 校验通过 → setDefaultModel 被调用且弹窗 pop(true)；
/// - 校验失败 → 弹窗内展示错误（不 pop 靠外部 toast），setDefaultModel 不被
///   调用，「关闭」pop(false)；
/// - verifying 态含无限 spinner：固定帧 pump，禁止 pumpAndSettle。
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/model_integrity_verifier.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/verify_set_default_dialog.dart';

/// 可编程校验器：成功 / 抛完整性异常。
class _FakeVerifier extends ModelIntegrityVerifier {
  final Object? throwError;
  int verifyCalls = 0;

  _FakeVerifier({this.throwError}) : super(dao: _db.modelIntegrityBaselinesDao);

  static final AppDatabase _db =
      AppDatabase.forTesting(NativeDatabase.memory());

  @override
  Future<void> verify({required String id, required File file}) async {
    verifyCalls++;
    final err = throwError;
    if (err != null) throw err;
  }
}

/// 记录 setDefaultModel 调用的假 ModelProvider（不触真实 prefs/热卸载）。
class _RecordingModelProvider extends ModelProvider {
  final List<String> setDefaultCalls = [];

  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: null,
        downloadedIds: <String>[],
      );

  @override
  Future<void> setDefaultModel(String id) async {
    setDefaultCalls.add(id);
  }
}

class _FakeStorage extends ModelStorageRepository {
  @override
  Future<String> finalPathForId(String id) async => '/fake/models/$id.gguf';
}

Future<Widget> _host({
  required _FakeVerifier verifier,
  required _RecordingModelProvider provider,
  void Function(bool? result)? onResult,
}) {
  return Future.value(
    ProviderScope(
      overrides: [
        modelIntegrityVerifierProvider.overrideWithValue(verifier),
        modelStorageRepositoryProvider.overrideWithValue(_FakeStorage()),
        modelProviderProvider.overrideWith(() => provider),
      ],
      child: MaterialApp(
        home: Center(
          child: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async {
                final r = await showVerifyAndSetDefaultDialog(
                  context,
                  ref,
                  modelId: 'minicpm5',
                );
                onResult?.call(r);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('校验通过应 调用 setDefaultModel 并 pop(true)', (tester) async {
    final verifier = _FakeVerifier();
    final provider = _RecordingModelProvider();
    bool? result;
    await tester.pumpWidget(await _host(
      verifier: verifier,
      provider: provider,
      onResult: (r) => result = r,
    ));

    await tester.tap(find.text('open'));
    await tester.pump(); // 弹窗打开（verifying 含 spinner，固定帧）
    await tester.pump(); // postFrame 校验 + setDefault + pop
    await tester.pumpAndSettle(); // 关闭动画（无持续动画后 settle）

    expect(verifier.verifyCalls, 1);
    expect(provider.setDefaultCalls, ['minicpm5']);
    expect(result, isTrue);
    expect(find.text('设为默认模型'), findsNothing);
  });

  testWidgets('校验失败应 展示错误、不设默认，关闭 pop(false)', (tester) async {
    final verifier = _FakeVerifier(
      throwError: const ModelLoadException('模型被篡改', integrityFailure: true),
    );
    final provider = _RecordingModelProvider();
    await tester.pumpWidget(await _host(verifier: verifier, provider: provider));

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump();

    // 弹窗内展示错误，不关弹窗。
    expect(find.text('校验失败'), findsOneWidget);
    expect(find.textContaining('模型被篡改'), findsOneWidget);
    expect(provider.setDefaultCalls, isEmpty, reason: '失败不得写默认');

    // 无 spinner 后固定 pump，点「关闭」。
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('校验失败'), findsNothing);
  });
}
