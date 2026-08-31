import 'dart:convert';

import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// JSON Schema → GBNF 转换器（SCHEMA-03）。
///
/// 参考 llama.cpp `json-schema-to-grammar` 思路，将 [SchemaNode] 树转成
/// GBNF（GGML BNF）受控解码文法，从采样层强制模型只产出可解析结构，根治
/// 弱模型吐符号乱码。仅覆盖弱模型可可靠产出的子集（object / string / enum /
/// number / bool）；不支持的节点（如 future array/ref）返回空串，由
/// [LlamadartRuntime] 退化为非约束流（[SchemaParser] 兜底）。
///
/// **2026-08-10 对齐 llamadart 官方 `JsonSchemaConverter` 格式**：
/// 之前版本用裸空格分隔 token、字段名与冒号直接拼接（`"\"key\""":"`），
/// llama.cpp `llama_grammar_init` 无法切分相邻字面量而报
/// `expecting newline or end`（LLamaException）。现对齐 llamadart
/// （lib/src/core/grammar/json_schema_converter.dart）的可靠格式：
/// - 定义 `space` 规则，token 间用 `space`（而非裸空格）；
/// - 字段 KV：`"\"key\"" space ":" space value`（字段名、冒号间用 `space`）；
/// - 对象包裹：`"{" space ... "}" space`；字段间 `"," space`；
/// - 枚举/基础类型后跟 `space`（如 `( "a" | "b" ) space`、`string space`），
///   避免规则引用（如 `string`）后紧跟右花括号字面量时切分歧义。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
class SchemaToGrammar {
  /// 自包含 `string` 规则定义（llamadart 封装的 GBNF 解析器**不提供** llama.cpp
  /// 原生的 `string` 内置规则，引用未定义规则会报
  /// `Undefined rule identifier 'string'`）。故此处显式定义，使生成的 grammar
  /// 完全自包含、不依赖任何内置规则。
  ///
  /// 【2026-08-02 修复】`.*` 通配 → 正向白名单 `char` 规则：
  /// `.*` 在 JSON `string` 上下文中无边界（不排除 `"`），模型不清楚何时输出
  /// `"` 闭合字符串，会持续消耗 token 直到 maxTokens 耗尽 → 不完整 JSON →
  /// jsonDecode FormatException → 业务层「输出格式无法识别」。
  ///
  /// 改为 `char*` 白名单字符类（枚举可显示 CJK 基础汉字 `/` 常用标点 `/` 空格/
  /// 换行/制表/ASCII 字母数字等），**排除 `"`**——从采样层强制 string 值不再
  /// 包含终结引号，grammar 状态机可自动推进到闭合 `"`。
  ///
  /// 仍不使用否定字符类 `[^"\\]`：CJK 多字节字符类字节级掩码会触发 llama.cpp
  /// 原生 SIGABRT（见 [SmartReplyService] `_replyGrammar` 注释），正向白名单
  /// 可规避该 abort（仅枚举合法字符，不构建「所有非引号字节」的掩码）。
  ///
  /// `一-龥` (U+4E00–U+9FA5) 覆盖基本 CJK 统一汉字区，足以应对日常对话润色。
  /// 如需覆盖扩 B+ 或全角符号（U+FF00+），可另行扩展范围（成本为 grammar 长度
  /// 略微增加，对 sampler 性能无实质影响）。
  // GBNF 字符类内 `-` 必须放在末尾才是字面量（`\-` 不是合法转义，会报
  // `unknown escape`）。`\n` / `\t` 在类内合法。
  static const String _charRule = r"char ::= [a-zA-Z0-9 .,!?;:'，。！？；：、（）()「」【】『』《》\n\t /_+@#$%&*=~|一-龥-]";

  /// 自包含 `string` 规则：以 `"` 包裹、内容为 [char] 的 0 或多次重复，末尾
  /// 消耗 [space]（对齐 llamadart，避免 `string` 规则引用后紧跟右花括号/逗号
  /// 字面量时切分歧义）。
  /// 与 [_charRule] 配合使用时，grammar 结尾需先定义 `char` 再定义 `string`
  /// （规则引用顺序无关，llama.cpp 按名称解析）。
  static const String _stringRule = 'string ::= "\\"" char* "\\"" space';

  /// `space` 规则（对齐 llamadart）：可匹配空、单个空格、或换行 + 缩进。
  /// llama.cpp 要求 token 之间可被明确分隔，`space` 保证所有字面量/规则引用
  /// 之间都有合法空白，避免 `expecting newline or end`。
  static const String _spaceRule = 'space ::= | " " | "\\n"{1,2} [ \\t]{0,20}';

  /// 进程内 GBNF 缓存容量（LRU）。同一 Skill 高频调用时避免重复生成——
  /// [toGBNF] 为纯函数（输入 Schema 树 → 输出文法串），key = Schema 结构哈希。
  static const int _cacheCapacity = 64;

  /// GBNF LRU 缓存：插入序即 LRU 序（读命中时重新插入置尾，容量超限淘汰头部）。
  static final Map<String, String> _cache = <String, String>{};

  /// 将 [schema] 转为 GBNF 文法串；若无法生成（空结构/未支持节点）返回空串。
  ///
  /// 始终追加自包含 [char] + [string] + [space] 规则定义，确保 `string`/`space`
  /// 引用合法（无引用时仅为休眠规则，无害）。[string] 依赖 [char] 作为内容
  /// 白名单，故需先定义 [char] 再定义 [string]（llama.cpp 按名称解析，顺序无关）。
  ///
  /// **LRU 缓存（PERF-02）**：key = `jsonEncode(schema.toJsonSchema())` 结构
  /// 哈希——相同结构的 Schema（不同实例）共享同一文法，消除同一 Skill 高频
  /// 调用时的重复生成。缓存读命中和插入均刷新 LRU 序；容量 [_cacheCapacity]
  /// 超限时淘汰最久未用条目（纯计算缓存，无失效语义，schema 结构即完整指纹）。
  static String toGBNF(SchemaNode schema) {
    final key = jsonEncode(schema.toJsonSchema());
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached; // 读命中：置尾刷新 LRU 序
      return cached;
    }
    final g = _generateGBNF(schema);
    final result = g.isEmpty ? '' : 'root ::= $g\n$_charRule\n$_stringRule\n$_spaceRule';
    if (_cache.length >= _cacheCapacity) {
      // 淘汰最久未用（头部 = 最早插入）。
      final eldest = _cache.keys.first;
      _cache.remove(eldest);
    }
    _cache[key] = result;
    return result;
  }

  /// 递归生成节点文法片段（不含 `root ::=` 前缀）。
  static String _generateGBNF(SchemaNode schema) {
    if (schema is SchemaObject) return _objectGBNF(schema);
    if (schema is SchemaEnum) return _enumGBNF(schema);
    if (schema is SchemaUnion) return _unionGBNF(schema);
    return _baseGBNF(schema);
  }

  /// 多选一文法：`( option1 | option2 | ... ) space`，采样层在分支间二选一，
  /// 选定后强制走完该分支的完整结构。
  ///
  /// 必须用括号分组：与 [_enumGBNF] 同因——GBNF 的 `|` 优先级最低，不加括号
  /// 会与外层对象序列冲突，导致 llama.cpp 编译 grammar 失败。
  static String _unionGBNF(SchemaUnion schema) {
    final alts = <String>[];
    for (final option in schema.options) {
      final g = _generateGBNF(option);
      if (g.isNotEmpty) alts.add(g);
    }
    if (alts.isEmpty) return '';
    return '( ${alts.join(' | ')} ) space';
  }

  /// 对象文法：`"{" space (k1:v1) "," space (k2:v2) ... "}" space`。
  ///
  /// **关键语法约束（llama.cpp GBNF 解析器）**：
  /// 1. 字段名必须作为**单个字面量 token** 生成（如 `"\"action\""`），即把 key
  ///    整体嵌入引号字面量内部，绝不能写成 `"\"" action "\""` 这种三段式——后者
  ///    会把裸 `action` 暴露为 GBNF **规则引用**（且 `action` 从未被定义），原生
  ///    解析器随即报 `error parsing grammar: expecting newline or end`。
  /// 2. **冒号 `:` 必须写成引号字面量 `":"`**，且字段名与 `":"` 之间、`":"` 与值
  ///    之间都用 `space` 分隔（对齐 llamadart）。绝不能把字段名与冒号直接拼接
  ///    成 `"\"key\""":"`（相邻字面量无分隔，llama.cpp 无法切分 → `expecting
  ///    newline or end`），也不能裸写 ` : `。
  /// 3. 字段间必须用逗号字面量 `"," space` 分隔（对齐 llamadart），不能仅靠空格
  ///    ——本 grammar 生成的文本需被下游 [SchemaParser] 当作**合法 JSON** 解析
  ///    （`jsonDecode`），JSON 对象字段间必须用逗号。
  ///
  /// **required 强制（根治弱模型输出空 arguments）**：
  /// - [SchemaObject.required] 中的字段为**强制**：不加 `?`，采样层必须产出。
  /// - 非 required 字段为可选：整段包 `( "," space "key" space ":" space value )?`。
  /// - 若 required 为空（全可选），退化为「全部可选、首字段无逗号、字段间
  ///   `"," space`」的旧逻辑，保证首字段无孤立逗号（合法 JSON）。
  /// - **字段排序**：必填字段统一排在前面（强制出现），可选字段追加在后。
  ///   原因：若可选字段排在必填前且被省略，必填字段的前置逗号会变成「对象内
  ///   首字段前逗号」→ 非法 JSON。必填前置保证省略可选字段后，必填序列仍以
  ///   无逗号字段开头。
  static String _objectGBNF(SchemaObject schema) {
    final entries = schema.properties.entries.toList();
    if (entries.isEmpty) return '"{" space "}" space';
    final requiredNames = schema.required.toSet();

    // 全可选 schema（required 为空）：退化为「按原顺序、首字段无逗号、字段间
    // `"," space`」的旧逻辑，保证首字段无孤立逗号（合法 JSON）。
    if (requiredNames.isEmpty) {
      final parts = <String>[];
      for (var i = 0; i < entries.length; i++) {
        final key = entries[i].key;
        final value = _generateGBNF(entries[i].value.node);
        parts.add('"\\"$key\\"" space ":" space $value');
      }
      return '"{" space ${parts.join(' "," space ')} "}" space';
    }

    // 必填在前、可选在后。必填字段强制出现（不包 `?`）；可选字段每段自含
    // 前置逗号并整段包 `(...)?`（省略时逗号一并省略）。
    final requiredEntries =
        entries.where((e) => requiredNames.contains(e.key)).toList();
    final optionalEntries =
        entries.where((e) => !requiredNames.contains(e.key)).toList();

    final requiredParts = <String>[];
    for (final e in requiredEntries) {
      requiredParts.add(
          '"\\"${e.key}\\"" space ":" space ${_generateGBNF(e.value.node)}');
    }
    final optionalParts = <String>[];
    for (final e in optionalEntries) {
      optionalParts.add(
          '( "," space "\\"${e.key}\\"" space ":" space ${_generateGBNF(e.value.node)})?');
    }
    final inner = <String>[
      if (requiredParts.isNotEmpty) requiredParts.join(' "," space '),
      if (optionalParts.isNotEmpty) optionalParts.join(' '),
    ].join(' ');
    return '"{" space $inner "}" space';
  }

  /// 枚举文法：各取值用引号字面量包裹，用 `|` 连接，末尾消耗 [space]。
  /// （如 `( "\"a\"" | "\"b\"" | "\"c\"" ) space`）。
  ///
  /// 必须用括号分组：GBNF 中 `|` 是优先级最低的交替操作符，若不加括号，
  /// 当枚举作为对象字段取值被嵌入到 `root ::= ...` 对象规则里时，`|` 会与
  /// 外层对象序列冲突，导致 llama.cpp 编译 grammar 失败（报
  /// `failed to initialize the requested grammar sampler`）。括号保证 `|`
  /// 仅作用于枚举内部，不影响外层结构。
  ///
  /// **【2026-08-02 修复】** 枚举值必须输出为带 JSON 引号的字符串
  /// （如 `"polish"`），而非裸词 `polish`。裸词不是合法 JSON，下游
  /// `jsonDecode` 会抛 FormatException →「输出格式无法识别」。
  /// GBNF 字面量 `"polish"` → 输出 `polish`（裸）；需改为
  /// `"\"polish\""` → 输出 `"polish"`（引号化）。
  static String _enumGBNF(SchemaEnum schema) {
    if (schema.values.isEmpty) return '';
    // `"\"" + v + "\""` → GBNF 字面量 `"\"polish\""` → 输出 `"polish"`
    final alt = schema.values.map((v) => '"\\"$v\\""').join(' | ');
    return '( $alt ) space';
  }

  /// 基础类型文法（string / number / bool），末尾均消耗 [space]。
  static String _baseGBNF(SchemaNode schema) {
    // 字符串内容引用自包含的 `string` 规则（见 [toGBNF] 末尾追加的 [_charRule]
    // + [_stringRule] 定义）；`string` 内部用 `char*` 白名单正向字符类，排除
    // `"` 同时规避 CJK 否定字符类 SIGABRT。`string` 规则末尾自带 `space`。
    if (schema is SchemaString) return 'string';
    if (schema is SchemaNumber) {
      // 数字通配：整数或小数（弱模型可靠子集）。仅 ASCII 数字，无 CJK 风险。
      return '[0-9]+ ("." [0-9]+)? space';
    }
    // 同枚举：bool 的 `|` 表达式必须用括号分组，避免破坏外层对象规则（见
    // [_enumGBNF] 注释）。
    if (schema is SchemaBool) return '( "true" | "false" ) space';
    // 未知基础节点（不应出现）退化为 string 通配，避免文法为空使采样失控。
    return 'string';
  }
}
