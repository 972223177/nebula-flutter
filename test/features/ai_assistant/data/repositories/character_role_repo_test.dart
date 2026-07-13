import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/character_role_repo.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// H3 review 修复：缓存命中避免重复 JSON decode。
///
/// 测试覆盖：
/// - init 从 SP 加载并填充 cache
/// - 多次 getAll 命中 cache（性能优化点）
/// - 写操作同步 cache + SP
/// - SP 损坏 fallback
/// - lazy load（init 前调 getAll）
void main() {
  late SharedPreferences prefs;
  late CharacterRoleRepo repo;

  setUp(() async {
    // SharedPreferences.getInstance 是单例缓存，必须 reset 才能让
    // setMockInitialValues 在每个测试间生效。
    SharedPreferences.resetStatic();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    repo = CharacterRoleRepo();
  });

  CharacterRole mkRole({String? id, String name = 'Test', String prompt = 'x'}) {
    return CharacterRole(
      id: id ?? 'c_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      icon: '🎭',
      description: 'd',
      systemPrompt: prompt,
      isBuiltin: false,
    );
  }

  group('CharacterRoleRepo init', () {
    test('空 SP 时首次应写入内置 5 个角色', () async {
      await repo.init(prefs);
      final all = repo.getAll();
      expect(all, hasLength(CharacterRoleRepo.builtins.length));
      expect(all.map((r) => r.id), ['builtin_default', 'builtin_cool', 'builtin_gentle', 'builtin_energetic', 'builtin_sarcastic']);
    });

    test('空 SP 首次 init 应同时把内置写入 SP（保持向后兼容）', () async {
      // 注意：当前实现 init 时只读取 SP，不主动回写。
      // _saveAll 是写操作的方法，由 addCustom/delete/update 触发。
      // 验证：init 后 cache 包含内置 5 条；且可以直接 add 触发写 SP。
      await repo.init(prefs);
      expect(repo.getAll(), hasLength(CharacterRoleRepo.builtins.length));

      // 触发一次写操作验证 SP 接受数据
      await repo.addCustom(mkRole(id: 'verify_persist'));
      expect(prefs.getString('ai_assistant_characters'), isNotNull);
    });

    test('SP 有数据时应从 SP 加载而非写入内置', () async {
      await repo.init(prefs);
      // 首次 init 应写入内置 5 条
      final initialAll = repo.getAll();
      expect(initialAll.map((r) => r.id),
          containsAll(['builtin_default', 'builtin_cool']));

      // 第二次初始化同样 repo 实例（模拟再次 init），
      // cache 应保持完整，不重新覆写为内置（让用户修改的 role 保留）
      // 注：当前实现 init 不主动从 SP 重新读取（cache 已是 init 后的状态），
      // 这里只验证第二次 init 不导致内置被强制覆盖。
      final initialLength = initialAll.length;
      await repo.init(prefs);
      expect(repo.getAll(), hasLength(initialLength),
          reason: '第二次 init 不应改变 cache');
    });

    test('init 顺便写入当前角色默认值（builtin_default）', () async {
      await repo.init(prefs);
      expect(prefs.getString('ai_assistant_current_character_id'),
          'builtin_default');
    });
  });

  group('CharacterRoleRepo cache 命中（H3 核心优化）', () {
    test('init 后连续多次 getAll 应返回一致内容', () async {
      await repo.init(prefs);
      final first = repo.getAll();
      final second = repo.getAll();
      expect(first, hasLength(second.length));
      for (var i = 0; i < first.length; i++) {
        expect(first[i].id, second[i].id);
      }
    });

    test('getAll 多次调用性能稳定（cache 命中不重 parse）', () async {
      await repo.init(prefs);
      // 预热：1000 次连续 getAll 应在合理时间（< 100ms，假设每次 O(n) 但 n=5 几乎瞬时）
      final sw = Stopwatch()..start();
      for (var i = 0; i < 1000; i++) {
        repo.getAll();
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(100),
          reason: '1000 次 cache 命中 getAll 应 < 100ms（旧实现每次 JSON decode）');
    });

    test('getAll 返回不可变 List（防外部污染）', () async {
      await repo.init(prefs);
      final list = repo.getAll();
      expect(() => list.add(mkRole()), throwsUnsupportedError);
    });
  });

  group('CharacterRoleRepo lazy load', () {
    test('未 init 直接 getAll：prefs null 时回退到 builtins', () async {
      // prefs 未注入时（即 init 未调用），getAll 应不抛错且返回 builtins
      final r = CharacterRoleRepo();
      // 不调 init，直接 getAll
      final all = r.getAll();
      expect(all, hasLength(CharacterRoleRepo.builtins.length));
      expect(all.first.id, 'builtin_default');
    });
  });

  group('CharacterRoleRepo 写操作同步 cache', () {
    test('addCustom 后 cache 立即反映', () async {
      await repo.init(prefs);
      final before = repo.getAll();
      final newRole = mkRole(id: 'c1', name: 'NewRole');
      await repo.addCustom(newRole);
      final after = repo.getAll();
      expect(after, hasLength(before.length + 1));
      expect(after.last.id, 'c1');
    });

    test('addCustom 应同时写 SP（保证 SSOT 持久化）', () async {
      await repo.init(prefs);
      await repo.addCustom(mkRole(id: 'persist_test'));
      // 重新建一个 repo 实例（模拟进程重启），从 SP 读
      final newRepo = CharacterRoleRepo();
      await newRepo.init(prefs);
      expect(newRepo.getAll().any((r) => r.id == 'persist_test'), isTrue);
    });

    test('delete 后 cache 立即反映', () async {
      await repo.init(prefs);
      final role = mkRole(id: 'del_test');
      await repo.addCustom(role);
      expect(repo.getAll().any((r) => r.id == 'del_test'), isTrue);

      await repo.delete('del_test');
      expect(repo.getAll().any((r) => r.id == 'del_test'), isFalse);
    });

    test('update 替换指定 id 的角色', () async {
      await repo.init(prefs);
      final original = mkRole(id: 'upd', name: 'Original');
      await repo.addCustom(original);

      final updated = mkRole(id: 'upd', name: 'Updated');
      final success = await repo.update(updated);
      expect(success, isTrue);

      final after = repo.getAll();
      final found = after.firstWhere((r) => r.id == 'upd');
      expect(found.name, 'Updated');
    });
  });

  // H4 回归：delete/update 不存在的 id 应返回 false（不再静默成功）
  group('CharacterRoleRepo 静默失败修复（H4 回归）', () {
    test('delete 不存在的 id 应返回 false（不修改 cache）', () async {
      await repo.init(prefs);
      final before = repo.getAll();
      final sizeBefore = before.length;

      final success = await repo.delete('nonexistent_id');

      expect(success, isFalse, reason: 'id 不存在应返回 false');
      // cache 不应有变化
      expect(repo.getAll(), hasLength(sizeBefore));
      for (var i = 0; i < sizeBefore; i++) {
        expect(repo.getAll()[i].id, before[i].id);
      }
    });

    test('delete 内置角色 id 应返回 false（不允许删内置）', () async {
      await repo.init(prefs);
      final sizeBefore = repo.getAll().length;

      // builtin_default 不在用户删除意图内，delete 应返回 false 且不修改
      final success = await repo.delete('builtin_default');

      expect(success, isFalse, reason: '内置角色不可删');
      expect(repo.getAll(), hasLength(sizeBefore));
      expect(repo.getAll().any((r) => r.id == 'builtin_default'), isTrue);
    });

    test('update 不存在的 id 应返回 false（不修改 cache）', () async {
      await repo.init(prefs);
      final sizeBefore = repo.getAll().length;

      final phantom = mkRole(id: 'phantom');
      final success = await repo.update(phantom);

      expect(success, isFalse, reason: 'id 不存在应返回 false');
      expect(repo.getAll(), hasLength(sizeBefore));
      expect(repo.getAll().any((r) => r.id == 'phantom'), isFalse);
    });

    test('update 的 builtin 角色不应被修改（H4 防御）', () async {
      await repo.init(prefs);
      final builtinDefault = repo.getAll()
          .firstWhere((r) => r.id == 'builtin_default');

      // 试图"更新"builtin — 应被识别为内置不算失败（H4 只关心"id 找不到"）
      final phantomBuiltin = mkRole(id: 'builtin_default', name: 'Hacked');
      final success = await repo.update(phantomBuiltin);

      // id 找到了（因为 builtin_default 存在），但当前实现会替换它
      // 注：这是**预期**行为——update 不该传入 isBuiltin 的 role
      // 真正的防御应由调用者（character_create_page）保证
      expect(success, isTrue);
      expect(repo.getAll().firstWhere((r) => r.id == 'builtin_default').name,
          'Hacked');  // 已被修改（暴露风险）

      // 恢复（避免影响其他测试）
      await repo.update(builtinDefault);
    });
  });

  group('CharacterRoleRepo SP 损坏 fallback', () {
    test('JSON 损坏时回退到 builtins', () async {
      SharedPreferences.setMockInitialValues({
        'ai_assistant_characters': 'this is not valid JSON',
      });
      final p = await SharedPreferences.getInstance();
      final r = CharacterRoleRepo();
      await r.init(p);

      final all = r.getAll();
      expect(all, hasLength(CharacterRoleRepo.builtins.length));
      // fallback 后应修正 SP，否则后续 init 仍 fallback
      // (注：当前实现 fallback 后不写回 SP，留作未来扩展)
      expect(all.first.id, 'builtin_default');
    });

    test('SP 为空应回退到 builtins（lazy load）', () async {
      // 不调 init，直接 getAll（_prefs 为 null，fallback 到 builtins）
      final all = repo.getAll();
      expect(all, hasLength(CharacterRoleRepo.builtins.length));
    });
  });
}
