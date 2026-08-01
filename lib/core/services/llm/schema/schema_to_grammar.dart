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
  /// 将 [schema] 转为 GBNF 文法串；若无法生成（空结构/未支持节点）返回空串。
  static String toGBNF(SchemaNode schema) {
    final g = _generateGBNF(schema);
    return g.isEmpty ? '' : 'root ::= $g';
  }

  /// 递归生成节点文法片段（不含 `root ::=` 前缀）。
  static String _generateGBNF(SchemaNode schema) {
    if (schema is SchemaObject) return _objectGBNF(schema);
    if (schema is SchemaEnum) return _enumGBNF(schema);
    return _baseGBNF(schema);
  }

  /// 对象文法：`{ "k1" : <v1> "k2" : <v2> ... }`，字段间仅用空格分隔。
  ///
  /// 字段名必须作为**单个字面量 token** 生成（如 `"\"action\""`），即把 key
  /// 整体嵌入引号字面量内部，绝不能写成 `"\"" action "\""` 这种三段式——后者
  /// 会把裸 `action` 暴露为 GBNF **规则引用**（且 `action` 从未被定义），原生
  /// 解析器随即报 `error parsing grammar: expecting newline or end`，进而
  /// `failed to initialize the requested grammar sampler`。同理 GBNF 不支持逗号
  /// 分隔，字段间仅靠 [parts.join] 的空格拼接。
  static String _objectGBNF(SchemaObject schema) {
    final entries = schema.properties.entries.toList();
    if (entries.isEmpty) return '"{ }"';
    final parts = <String>[];
    for (var i = 0; i < entries.length; i++) {
      final key = entries[i].key;
      final value = _generateGBNF(entries[i].value.node);
      // 字段名整体包进字面量引号：`"\"<key>\""`（一个连续 token，表示字符串
      // 字面量 "<key>"），避免 key 被当成未定义规则引用。
      parts.add('"\\"$key\\"" : $value');
    }
    // 引号内的 JSON 对象：用字面量 `"{"` / `"}"` 包裹字段序列（空格分隔）。
    return '"{" ${parts.join(' ')} "}"';
  }

  /// 枚举文法：各取值字面量用 `|` 连接（如 `( "a" | "b" | "c" )`）。
  ///
  /// 必须用括号分组：GBNF 中 `|` 是优先级最低的交替操作符，若不加括号，
  /// 当枚举作为对象字段取值被嵌入到 `root ::= ...` 对象规则里时，`|` 会与
  /// 外层对象序列冲突，导致 llama.cpp 编译 grammar 失败（报
  /// `failed to initialize the requested grammar sampler`）。括号保证 `|`
  /// 仅作用于枚举内部，不影响外层结构。
  static String _enumGBNF(SchemaEnum schema) {
    if (schema.values.isEmpty) return '';
    final alt = schema.values.map((v) => '"$v"').join(' | ');
    return '( $alt )';
  }

  /// 基础类型文法（string / number / bool）。
  static String _baseGBNF(SchemaNode schema) {
    // 弱模型对多字节 CJK 字符类的字节级掩码会触发 llama.cpp 原生 SIGABRT
    // （见 smart_reply_service.dart grammar 注释），故字符串内容用**任意字符
    // 通配 `string`**（GBNF 内置规则）而非 `[一-鿿…]`，规避该 bug。
    if (schema is SchemaString) return 'string';
    if (schema is SchemaNumber) {
      // 数字通配：整数或小数（弱模型可靠子集）。
      return '[0-9]+ ("." [0-9]+)?';
    }
    // 同枚举：bool 的 `|` 表达式必须用括号分组，避免破坏外层对象规则（见
    // [_enumGBNF] 注释）。
    if (schema is SchemaBool) return '( "true" | "false" )';
    // 未知基础节点（不应出现）退化为 string 通配，避免文法为空使采样失控。
    return 'string';
  }
}
