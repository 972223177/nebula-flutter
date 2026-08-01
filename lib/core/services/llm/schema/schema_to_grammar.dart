import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// JSON Schema → GBNF 转换器（SCHEMA-03）。
///
/// 参考 llama.cpp `json-schema-to-grammar` 思路，将 [SchemaNode] 树转成
/// GBNF（GGML BNF）受控解码文法，从采样层强制模型只产出可解析结构，根治
/// 弱模型吐符号乱码。仅覆盖弱模型可可靠产出的子集（object / string / enum /
/// number / bool）；不支持的节点（如 future array/ref）返回空串，由
/// [LlamadartRuntime] 退化为非约束流（[SchemaParser] 兜底）。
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

  /// 自包含 `string` 规则：以 `"` 包裹、内容为 [char] 的 0 或多次重复。
  /// 与 [_charRule] 配合使用时，grammar 结尾需先定义 `char` 再定义 `string`
  /// （规则引用顺序无关，llama.cpp 按名称解析）。
  static const String _stringRule = 'string ::= "\\"" char* "\\""';

  /// 将 [schema] 转为 GBNF 文法串；若无法生成（空结构/未支持节点）返回空串。
  ///
  /// 始终追加自包含 [char] + [string] 规则定义，确保 `string` 引用合法
  /// （无引用时仅为休眠规则，无害）。[string] 依赖 [char] 作为内容白名单，
  /// 故需先定义 [char] 再定义 [string]（llama.cpp 按名称解析，顺序无关）。
  static String toGBNF(SchemaNode schema) {
    final g = _generateGBNF(schema);
    if (g.isEmpty) return '';
    return 'root ::= $g\n$_charRule\n$_stringRule';
  }

  /// 递归生成节点文法片段（不含 `root ::=` 前缀）。
  static String _generateGBNF(SchemaNode schema) {
    if (schema is SchemaObject) return _objectGBNF(schema);
    if (schema is SchemaEnum) return _enumGBNF(schema);
    return _baseGBNF(schema);
  }

  /// 对象文法：`{ "k1":<v1> "k2":<v2> ... }`，字段间仅用空格分隔。
  ///
  /// **关键语法约束（llama.cpp GBNF 解析器）**：
  /// 1. 字段名必须作为**单个字面量 token** 生成（如 `"\"action\""`），即把 key
  ///    整体嵌入引号字面量内部，绝不能写成 `"\"" action "\""` 这种三段式——后者
  ///    会把裸 `action` 暴露为 GBNF **规则引用**（且 `action` 从未被定义），原生
  ///    解析器随即报 `error parsing grammar: expecting newline or end`。
  /// 2. **冒号 `:` 必须写成引号字面量 `":"`**，绝不能裸写 ` : `。GBNF 的序列元素
  ///    只认引号字面量 / 字符类 `[...]` / 规则引用（小写单词）/ 分组 `(...)` / `.`
  ///    这些起始字符，**裸 `:` 不是任何合法元素的起始**，解析器遇到它会提前结束
  ///    序列，剩余字符触发 `expecting newline or end`（进而
  ///    `failed to initialize the requested grammar sampler`）。官方
  ///    `json_schema_to_grammar.py` 正是用 `"\"" space ":" space ...` 把 `:` 包进
  ///    引号字面量。
  /// 3. 字段间必须用逗号字面量 `","` 分隔，**不能仅靠空格**。GBNF 序列元素间的裸
  ///    空格会被解析器跳过，但本 grammar 生成的文本需被下游 [SchemaParser] 当作
  ///    **合法 JSON** 解析（`jsonDecode`）；JSON 对象字段间必须用逗号，否则
  ///    `jsonDecode` 抛 FormatException → 业务层报「输出格式无法识别」。官方
  ///    `json_schema_to_grammar.py` 正是用 `","` 字面量分隔 KV。
  static String _objectGBNF(SchemaObject schema) {
    final entries = schema.properties.entries.toList();
    if (entries.isEmpty) return '"{ }"';
    final parts = <String>[];
    for (var i = 0; i < entries.length; i++) {
      final key = entries[i].key;
      final value = _generateGBNF(entries[i].value.node);
      // 字段名整体包进字面量引号：`"\"<key>\""`（一个连续 token，表示字符串
      // 字面量 "<key>"）；其后紧跟 `":"` 字面量（而非裸 `:`）。二者之间不留裸
      // 空格，避免被误解；值之前的裸空格由解析器统一跳过。
      parts.add('"\\"$key\\""":" $value');
    }
    // 引号内的 JSON 对象：用字面量 `"{"` / `"}"` 包裹字段序列，字段间用 `","`
    // 字面量分隔（逗号必须包进引号，裸逗号 `,` 同样不是 GBNF 合法元素起始，
    // 会触发 expecting newline or end），生成合法 JSON 便于下游 jsonDecode。
    return '"{" ${parts.join(' "," ')} "}"';
  }

  /// 枚举文法：各取值用引号字面量包裹，用 `|` 连接
  /// （如 `( "\"a\"" | "\"b\"" | "\"c\"" )`）。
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
    return '( $alt )';
  }

  /// 基础类型文法（string / number / bool）。
  static String _baseGBNF(SchemaNode schema) {
    // 字符串内容引用自包含的 `string` 规则（见 [toGBNF] 末尾追加的 [_charRule]
    // + [_stringRule] 定义）；`string` 内部用 `char*` 白名单正向字符类，排除
    // `"` 同时规避 CJK 否定字符类 SIGABRT。
    if (schema is SchemaString) return 'string';
    if (schema is SchemaNumber) {
      // 数字通配：整数或小数（弱模型可靠子集）。仅 ASCII 数字，无 CJK 风险。
      return '[0-9]+ ("." [0-9]+)?';
    }
    // 同枚举：bool 的 `|` 表达式必须用括号分组，避免破坏外层对象规则（见
    // [_enumGBNF] 注释）。
    if (schema is SchemaBool) return '( "true" | "false" )';
    // 未知基础节点（不应出现）退化为 string 通配，避免文法为空使采样失控。
    return 'string';
  }
}
