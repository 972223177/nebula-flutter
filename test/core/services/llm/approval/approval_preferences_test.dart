/// ApprovalPreferences 模型 + Notifier 持久化测试（04-02 / APPROVAL-04）。
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:shared_preferences/shared_preferences.dart';

/// 内存版 SharedPreferences Fake（仅实现测试所需方法）。
class _FakePrefs implements SharedPreferences {
  final Map<String, Object> _store = {};

  @override
  Set<String> getKeys() => Set<String>.from(_store.keys);

  @override
  String? getString(String key) => _store[key] as String?;

  @override
  bool? getBool(String key) => _store[key] as bool?;

  @override
  int? getInt(String key) => _store[key] as int?;

  @override
  double? getDouble(String key) => _store[key] as double?;

  @override
  List<String>? getStringList(String key) => _store[key] as List<String>?;

  @override
  bool containsKey(String key) => _store.containsKey(key);

  @override
  Future<bool> setString(String key, String value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setInt(String key, int value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setStringList(String key, List<String> value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _store.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    _store.clear();
    return true;
  }

  @override
  Future<void> reload() async {}

  @override
  Future<bool> commit() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('ApprovalPreferences 序列化', () {
    test('默认构造 toJson → fromJson 往返一致', () {
      const prefs = ApprovalPreferences();
      final restored = ApprovalPreferences.fromJson(prefs.toJson());
      expect(restored.globalMode, ApprovalGlobalMode.alwaysAsk);
      expect(restored.trustedSkills, isEmpty);
      expect(restored.recentlyRejected, isEmpty);
    });

    test('含 trustedSkills + recentlyRejected 的往返一致', () {
      final prefs = ApprovalPreferences(
        globalMode: ApprovalGlobalMode.trustAll,
        trustedSkills: {'ReplySkill', 'PolishSkill'},
        recentlyRejected: {'SearchSkill': DateTime(2026, 7, 30, 12, 0)},
      );
      final restored = ApprovalPreferences.fromJson(prefs.toJson());
      expect(restored.globalMode, ApprovalGlobalMode.trustAll);
      expect(restored.trustedSkills, {'ReplySkill', 'PolishSkill'});
      expect(restored.recentlyRejected, contains('SearchSkill'));
      expect(
        restored.recentlyRejected['SearchSkill'],
        DateTime(2026, 7, 30, 12, 0),
      );
    });

    test('fromJson 缺字段/非法值回退默认不抛', () {
      final restored = ApprovalPreferences.fromJson(<String, dynamic>{
        'globalMode': 'not_a_mode',
        'trustedSkills': 'not_a_list',
        'recentlyRejected': <String, dynamic>{'k': 123},
      });
      expect(restored.globalMode, ApprovalGlobalMode.alwaysAsk);
      expect(restored.trustedSkills, isEmpty);
      expect(restored.recentlyRejected, isEmpty);
    });
  });

  group('ApprovalPreferencesNotifier 持久化', () {
    late ProviderContainer container;
    late _FakePrefs prefs;

    setUp(() {
      prefs = _FakePrefs();
      container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
    });

    tearDown(() => container.dispose());

    test('空存储 build 返回默认', () {
      final state = container.read(approvalPreferencesProvider);
      expect(state.globalMode, ApprovalGlobalMode.alwaysAsk);
      expect(state.trustedSkills, isEmpty);
    });

    test('setGlobalMode 更新 state 且写盘，重读一致', () {
      container
          .read(approvalPreferencesProvider.notifier)
          .setGlobalMode(ApprovalGlobalMode.trustAll);
      expect(
        container.read(approvalPreferencesProvider).globalMode,
        ApprovalGlobalMode.trustAll,
      );
      final raw = prefs.getString(kApprovalPrefsKey);
      expect(raw, isNotNull);
      final reloaded = ApprovalPreferences.fromJson(
        jsonDecode(raw!) as Map<String, dynamic>,
      );
      expect(reloaded.globalMode, ApprovalGlobalMode.trustAll);
    });

    test('trustSkill 加入集合并写盘', () {
      container
          .read(approvalPreferencesProvider.notifier)
          .trustSkill('ReplySkill');
      expect(
        container.read(approvalPreferencesProvider).trustedSkills,
        contains('ReplySkill'),
      );
      final reloaded = ApprovalPreferences.fromJson(
        jsonDecode(prefs.getString(kApprovalPrefsKey)!) as Map<String, dynamic>,
      );
      expect(reloaded.trustedSkills, contains('ReplySkill'));
    });

    test('untrustSkill 移除集合并写盘', () {
      final notifier = container.read(approvalPreferencesProvider.notifier);
      notifier.trustSkill('ReplySkill');
      notifier.untrustSkill('ReplySkill');
      expect(
        container.read(approvalPreferencesProvider).trustedSkills,
        isNot(contains('ReplySkill')),
      );
      final reloaded = ApprovalPreferences.fromJson(
        jsonDecode(prefs.getString(kApprovalPrefsKey)!) as Map<String, dynamic>,
      );
      expect(reloaded.trustedSkills, isNot(contains('ReplySkill')));
    });
  });
}
