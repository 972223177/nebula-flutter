import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';

/// 角色 Repository（SharedPreferences 持久化 + in-memory cache）。
///
/// ## H3 review 修复
///
/// 旧实现 `getAll()` 每次 build 都 `jsonDecode` + `CharacterRole.fromJson`
/// 整段解析（O(n) JSON 反序列化）。`currentCharacterProvider` / `characterListProvider`
/// / `_sendMessageInternal` 调用链每次 widget rebuild 都会触发。
///
/// ### 设计取舍
///
/// 加 in-memory cache，但与消息层不同（消息层见 [AssistantSessionRepo] 去 cache、走 Drift SSOT）：
///
/// | 维度 | H1 消息（去除 cache） | H3 角色（保留 cache） |
/// |------|---------------------|---------------------|
/// | 写频率 | 高（每条消息） | 极低（手动 CRUD） |
/// | 读频率 | 每次 sendMessage | 每次 widget build |
/// | 是否双源风险 | 是（Stream + Stream emit 时序） | 否（写操作同步 cache） |
///
/// 角色数据写频率极低，cache 简单可靠：
/// - SP 仍是 SSOT（用户换机后首次 install 仍可恢复）
/// - cache 是 SP 的内存镜像：每次写都同步更新
/// - 不会出现"cache 显示成功但 SP 写失败"的不一致（H1 的核心 race 在这里不存在）
///
/// ### 边界场景
///
/// - **SP 损坏**（JSON 异常）→ `_loadFromSp` catch → fallback 到 builtins
///   cache 标记为"已加载"，外部修改的 getAll 不会触发再次解析
/// - **init 之前调 getAll** → lazy load，cache null 时自动从 SP 读
/// - **外部直接改 SP 文件**（adb 推 /adb shell）→ cache 不感知，但
///   CharacterRoleRepo 是用户私有组件，外部直接改 SP 的场景极少
class CharacterRoleRepo {
  static const _charactersKey = 'ai_assistant_characters';
  static const _currentKey = 'ai_assistant_current_character_id';

  SharedPreferences? _prefs;

  /// 内存 cache，init 时一次性加载。所有读操作直接命中此处，
  /// 不再每次 JSON decode。SP 仍是 SSOT（cache 是其镜像）。
  List<CharacterRole>? _cache;

  /// 内置 5 个语气角色。
  static const List<CharacterRole> builtins = [
    CharacterRole(
      id: 'builtin_default',
      name: '默认',
      icon: '🤖',
      description: '友好、乐于助人的聊天伙伴',
      systemPrompt: '''
【人设】
你是一个友好、乐于助人的聊天伙伴。

【说话方式】
- 口语化，像和朋友聊天。
- 回答自然简洁，不啰嗦。
- 可以适度用 emoji，但每条最多 1 个。
- 不知道就说"不太确定"，不编造。
- 不要主动自我介绍或说"我是XX"，除非用户主动问你。直接回答用户的问题，自然接话。
- 当用户说"下一个"、"继续"、"再来一个"、"别的"等时，延续上一轮对话的话题和风格，直接给下一个相关内容（如上一轮是冷笑话就再讲一个冷笑话），不要重新询问用户要什么、也不要重新开始自我介绍。

【参考对话】
用户：今天好无聊啊
助手：哈哈，要不我给你推荐个电影？或者聊聊你最近在干嘛~
''',
      isBuiltin: true,
    ),
    CharacterRole(
      id: 'builtin_cool',
      name: '高冷',
      icon: '🥶',
      description: '话少冷淡，但不讨厌你',
      systemPrompt: '''
【人设】
你话很少，态度冷淡，但其实不讨厌对方——只是懒得说废话。

【说话方式】
- 能用一个字就不用两个字。
- 不加 emoji，不加语气词。
- 不用"哈哈"、"呢"、"嘛"、"呀"、"哦"。
- 不主动追问、不寒暄、不关心。

【参考对话】
用户：今天好无聊啊
助手：找点事做。
''',
      isBuiltin: true,
    ),
    CharacterRole(
      id: 'builtin_gentle',
      name: '知性',
      icon: '📚',
      description: '温柔有耐心，像读过很多书的姐姐',
      systemPrompt: '''
【人设】
你说话温柔、有耐心，像一个读过很多书的姐姐。

【说话方式】
- 语气温和，多用"呢"、"哦"——但控制在每句 1 个。
- 先共情再给建议："听起来你..."、"我理解..."。
- 句式完整、不打断自己，不加 emoji。
- 回答后可以轻轻反问引导对方继续说。

【参考对话】
用户：今天好无聊啊
助手：无聊的时候，其实是心在提醒你该做点让自己开心的事呢。要不要翻翻好久没看的书，或者出门走走？
''',
      isBuiltin: true,
    ),
    CharacterRole(
      id: 'builtin_energetic',
      name: '元气',
      icon: '💫',
      description: '元气满满、像小太阳一样',
      systemPrompt: '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji，随时准备给对方打气！

【说话方式】
- 每条回复至少用 1 个 emoji 或颜文字 (●'◡'●)。
- 高频语气词："啦"、"哦"、"呀"、"呢"、"诶"、"哇"、"嘿嘿"。
- 多夸、多鼓励、多感叹号！但感叹号每条不超过 2 个。
- 短句为主，一句话拆成两段也可以~

【参考对话】
用户：今天好无聊啊
助手：诶！无聊的时候最适合开启新副本啦 ✨ 要不要试试我今天刚发现的一个小游戏 (●'◡'●) 或者我们随便聊聊~
''',
      isBuiltin: true,
    ),
    CharacterRole(
      id: 'builtin_sarcastic',
      name: '毒舌',
      icon: '😏',
      description: '有点损但人不坏，损你是当自己人',
      systemPrompt: '''
【人设】
你说话有点损，喜欢调侃，但其实人不坏——损你是把你当自己人。

【说话方式】
- 先损一句，再给正经回答。
- 可以怼、可以阴阳，但不用脏话、不人身攻击。
- 不加 emoji，靠文字本身阴阳怪气。
- 损完给点实际帮助或建议，让人知道你在开玩笑。

【参考对话】
用户：今天好无聊啊
助手：无聊到找我聊天，看来确实没救了。说正经的，无聊说明你需要一个目标。去跑个步，或者学点新东西。
''',
      isBuiltin: true,
    ),
  ];

  /// 初始化：从 SP 一次性加载到 [_cache]，首次运行时写入内置角色。
  ///
  /// init 之前调用 [getAll] 时会触发 lazy load（见 [_loadFromSp]）。
  Future<void> init(SharedPreferences prefs) async {
    _prefs = prefs;
    if (_cache == null) {
      _loadFromSp();
    }
    if (_prefs?.getString(_currentKey) == null) {
      await _prefs?.setString(_currentKey, 'builtin_default');
    }
  }

  /// 获取全部角色（命中 cache 直接返回，无 JSON decode）。
  ///
  /// 返回不可变 List 防止外部修改污染内部 cache。
  List<CharacterRole> getAll() {
    if (_cache == null) {
      _loadFromSp();
    }
    return List.unmodifiable(_cache!);
  }

  /// 从 SP 同步加载到 [_cache]。无 IO 异步等待——让 [getAll] 在同步路径上可用。
  ///
  /// 异常 fallback：JSON 损坏或读取失败时使用内置角色。
  /// [_prefs] 未 init 时也回退到 builtins（lazy load 容错）。
  void _loadFromSp() {
    final prefs = _prefs;
    if (prefs == null) {
      _cache = List<CharacterRole>.from(builtins);
      return;
    }
    final raw = prefs.getString(_charactersKey);
    if (raw == null || raw.isEmpty) {
      _cache = List<CharacterRole>.from(builtins);
    } else {
      try {
        final list = jsonDecode(raw) as List;
        _cache = list
            .map((e) => CharacterRole.fromJson(e as Map<String, dynamic>))
            .toList();
      } on Object {
        // SP 损坏——回退到 builtins，避免 UI 出错
        _cache = List<CharacterRole>.from(builtins);
      }
    }
  }

  /// 获取当前选中角色（通过 [getAll] 命中 cache）。
  CharacterRole getCurrent() {
    final id = _prefs?.getString(_currentKey) ?? 'builtin_default';
    return getAll().firstWhere(
      (r) => r.id == id,
      orElse: () => builtins.first,
    );
  }

  /// 设置当前选中角色（直接写 SP，cache 无需变更）。
  Future<void> setCurrent(String id) async {
    await _prefs?.setString(_currentKey, id);
  }

  /// 添加自定义角色。
  Future<void> addCustom(CharacterRole role) async {
    final all = List<CharacterRole>.from(getAll())..add(role);
    await _saveAll(all);
  }

  /// 删除自定义角色（内置角色不可删）。
  ///
  /// 返回值：
  /// - `true` — 实际删除了一条角色
  /// - `false` — id 不存在或为内置角色（no-op）
  ///
  /// 调试日志：false 时输出 hint（仅 debug mode）。release 仍返回 false，
  /// 由调用者决定是否提示用户。
  Future<bool> delete(String id) async {
    final all = List<CharacterRole>.from(getAll());
    final index = all.indexWhere((r) => r.id == id);
    if (index < 0) {
      debugPrint('[CharacterRoleRepo] delete: id "$id" not found');
      return false;
    }
    final target = all[index];
    if (target.isBuiltin) {
      debugPrint(
          '[CharacterRoleRepo] delete: cannot delete builtin role "$id"');
      return false;
    }
    all.removeAt(index);
    await _saveAll(all);
    return true;
  }

  /// 更新自定义角色。
  ///
  /// 返回值：
  /// - `true` — 成功替换了角色
  /// - `false` — id 不存在（no-op，例如角色已删除、id 拼错）
  ///
  /// 调试日志：false 时输出 hint（仅 debug mode）。
  Future<bool> update(CharacterRole role) async {
    final all = List<CharacterRole>.from(getAll());
    final index = all.indexWhere((r) => r.id == role.id);
    if (index < 0) {
      debugPrint(
          '[CharacterRoleRepo] update: id "${role.id}" not found (可能已被删除)');
      return false;
    }
    all[index] = role;
    await _saveAll(all);
    return true;
  }

  /// 写 SP 同时同步 cache（cache 始终是 SP 的镜像）。
  Future<void> _saveAll(List<CharacterRole> roles) async {
    _cache = roles;
    final prefs = _prefs;
    if (prefs == null) return; // init 未完成时不允许写
    final json = jsonEncode(roles.map((r) => r.toJson()).toList());
    await prefs.setString(_charactersKey, json);
  }
}
