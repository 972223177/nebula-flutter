/// ApprovalPreferences 模型 + Notifier 单测（APPROVAL-04）。
///
/// 用 flutter_test + 手动 Fake SharedPreferences（不引 mockito，遵循 CODEBUDDY 测试铁律）。
/// 模型往返测试为纯 Dart 逻辑；Notifier 测试经 ProviderContainer override
/// sharedPreferencesProvider。
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:shared_preferences/shared_preferences.dart';

/// 内存版 SharedPreferences Fake（仅实现测试所需方法，其余走 noSuchMethod）。
class _FakeSharedPreferences implements SharedPreferences {
  final Map<String, Object> _store = {};

  /// 记录最近一次写入的键，供断言校验。
  String? lastWrittenKey;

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
    lastWrittenKey = key;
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

ProviderContainer _containerWith(_FakeSharedPreferences prefs) => ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );

void main() {
  group('ApprovalPreferences 模型', () {
    test('默认 const 构造：alwaysAsk + 空集合', () {
      const p = ApprovalPreferences();
      expect(p.globalMode, ApprovalGlobalMode.alwaysAsk);
      expect(p.trustedSkills, isEmpty);
      expect(p.recentlyRejected, isEmpty);
    });

    test('copyWith 仅改指定字段', () {
      const p = ApprovalPreferences();
      final p2 = p.copyWith(globalMode: ApprovalGlobalMode.trustAll);
      expect(p2.globalMode, ApprovalGlobalMode.trustAll);
      expect(p2.trustedSkills, isEmpty);
      final p3 = p2.copyWith(trustedSkills: {'ReplySkill'});
      expect(p3.trustedSkills, {'ReplySkill'});
      expect(p3.globalMode, ApprovalGlobalMode.trustAll);
    });

    test('toJson → fromJson 往返一致（含 recentlyRejected 时间）', () {
      final p = ApprovalPreferences(
        globalMode: ApprovalGlobalMode.trustAll,
        trustedSkills: {'ReplySkill', 'SearchSkill'},
        recentlyRejected: {'BadSkill': DateTime(2026, 7, 30, 12, 0, 0)},
      );
      final json = p.toJson();
      final back = ApprovalPreferences.fromJson(json);
      expect(back.globalMode, ApprovalGlobalMode.trustAll);
      expect(back.trustedSkills, {'ReplySkill', 'SearchSkill'});
      expect(back.recentlyRejected, isNotEmpty);
      expect(back.recentlyRejected['BadSkill'], DateTime(2026, 7, 30, 12, 0, 0));
    });

    test('空/缺字段 JSON 反序列化不抛且回退默认', () {
      final p = ApprovalPreferences.fromJson(const <String, dynamic>{});
      expect(p.globalMode, ApprovalGlobalMode.alwaysAsk);
      expect(p.trustedSkills, isEmpty);
      expect(p.recentlyRejected, isEmpty);
    });

    test('非法 globalMode 字符串回退 alwaysAsk', () {
      final p = ApprovalPreferences.fromJson(const {
        'globalMode': 'nonsense',
      });
      expect(p.globalMode, ApprovalGlobalMode.alwaysAsk);
    });

    test('recentlyRejected 含非法时间项被跳过', () {
      final p = ApprovalPreferences.fromJson(const {
        'recentlyRejected': {'A': 'not-a-date', 'B': '2026-01-01T00:00:00.000'},
      });
      expect(p.recentlyRejected, contains('B'));
      expect(p.recentlyRejected, isNot(contains('A')));
    });
  });

  group('ApprovalPreferencesNotifier 持久化', () {
    test('build 空存储返回默认 alwaysAsk + 空 trustedSkills', () {
      final prefs = _FakeSharedPreferences();
      final container = _containerWith(prefs);
      final state = container.read(approvalPreferencesProvider);
      expect(state.globalMode, ApprovalGlobalMode.alwaysAsk);
      expect(state.trustedSkills, isEmpty);
      container.dispose();
    });

    test('build 从存储恢复已持久化偏好', () {
      final prefs = _FakeSharedPreferences();
      prefs._store[kApprovalPrefsKey] = jsonEncode(const ApprovalPreferences(
        globalMode: ApprovalGlobalMode.trustAll,
        trustedSkills: {'ReplySkill'},
      ).toJson());
      final container = _containerWith(prefs);
      final state = container.read(approvalPreferencesProvider);
      expect(state.globalMode, ApprovalGlobalMode.trustAll);
      expect(state.trustedSkills, {'ReplySkill'});
      container.dispose();
    });

    test('setGlobalMode 改 state 且写盘（键 kApprovalPrefsKey）', () {
      final prefs = _FakeSharedPreferences();
      final container = _containerWith(prefs);
      final notifier = container.read(approvalPreferencesProvider.notifier);
      notifier.setGlobalMode(ApprovalGlobalMode.trustAll);
      expect(container.read(approvalPreferencesProvider).globalMode,
          ApprovalGlobalMode.trustAll);
      expect(prefs.lastWrittenKey, kApprovalPrefsKey);
      final persisted =
          ApprovalPreferences.fromJson(jsonDecode(prefs.getString(kApprovalPrefsKey)!) as Map<String, dynamic>);
      expect(persisted.globalMode, ApprovalGlobalMode.trustAll);
      container.dispose();
    });

    test('trustSkill / untrustSkill 改 state 且写盘', () {
      final prefs = _FakeSharedPreferences();
      final container = _containerWith(prefs);
      final notifier = container.read(approvalPreferencesProvider.notifier);
      notifier.trustSkill('ReplySkill');
      expect(container.read(approvalPreferencesProvider).trustedSkills,
          {'ReplySkill'});
      notifier.trustSkill('SearchSkill');
      expect(container.read(approvalPreferencesProvider).trustedSkills,
          {'ReplySkill', 'SearchSkill'});
      notifier.untrustSkill('ReplySkill');
      expect(container.read(approvalPreferencesProvider).trustedSkills,
          {'SearchSkill'});
      final persisted =
          ApprovalPreferences.fromJson(jsonDecode(prefs.getString(kApprovalPrefsKey)!) as Map<String, dynamic>);
      expect(persisted.trustedSkills, {'SearchSkill'});
      container.dispose();
    });

    test('recordRejection 记录时间与写盘', () {
      final prefs = _FakeSharedPreferences();
      final container = _containerWith(prefs);
      final notifier = container.read(approvalPreferencesProvider.notifier);
      notifier.recordRejection('BadSkill');
      final state = container.read(approvalPreferencesProvider);
      expect(state.recentlyRejected, contains('BadSkill'));
      expect(state.recentlyRejected['BadSkill'], isA<DateTime>());
      final persisted =
          ApprovalPreferences.fromJson(jsonDecode(prefs.getString(kApprovalPrefsKey)!) as Map<String, dynamic>);
      expect(persisted.recentlyRejected, contains('BadSkill'));
      container.dispose();
    });
  });
}
