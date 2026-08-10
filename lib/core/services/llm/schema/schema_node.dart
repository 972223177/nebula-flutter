/// JSON Schema 抽象（SCHEMA-01 / 弱模型结构化输出三件套之一）。
///
/// 用强类型 Dart 树取代「模型吐自由文本 → 正则解析」的脆弱做法。
/// [toJsonSchema] 产出标准 JSON Schema dict，供 [SchemaParser] 校验、
/// [SchemaToGrammar] 转 GBNF。仅覆盖弱模型可可靠产出的子集（object /
/// string / enum / number / bool），不引入 nullable / array / refs 等
/// 弱模型易出错的复杂结构（§11.1.1 基础实现，Phase 1b 实战扩展）。
///
/// 本文件为纯 Dart，**不 import package:flutter**，保证可在无 Flutter 依赖
/// 的测试文件独立使用（SKILL-01 收口思路沿用到 schema 层）。
library;

/// Schema 节点抽象（sealed：穷尽类型由 [SchemaObject] / [SchemaEnum] 构成）。
sealed class SchemaNode {
  const SchemaNode();

  /// 转为 JSON Schema dict（供 [SchemaParser] / [SchemaToGrammar] 读取）。
  Map<String, dynamic> toJsonSchema();
}

/// 对象节点：一组具名字段 + 必填列表。
///
/// 对应 JSON Schema `{"type":"object","properties":{...},"required":[...]}`。
///
/// [properties] 字段名 → [SchemaField]（含子节点 + 描述 + 是否必填）；
/// [required] 必填字段名列表（通常应与各 [SchemaField.required] 一致，
/// 由构造方保证，作为 [SchemaParser] 的权威必填集合）。
class SchemaObject extends SchemaNode {
  /// 具名字段表。
  final Map<String, SchemaField> properties;

  /// 必填字段名列表。
  final List<String> required;

  const SchemaObject({required this.properties, this.required = const []});

  @override
  Map<String, dynamic> toJsonSchema() {
    final props = <String, dynamic>{};
    for (final e in properties.entries) {
      props[e.key] = e.value.node.toJsonSchema();
      if (e.value.description != null) {
        (props[e.key] as Map<String, dynamic>)['description'] =
            e.value.description;
      }
    }
    final out = <String, dynamic>{
      'type': 'object',
      'properties': props,
    };
    if (required.isNotEmpty) out['required'] = List<String>.from(required);
    return out;
  }
}

/// 枚举节点：限定的字符串取值集合。
///
/// 对应 JSON Schema `{"type":"string","enum":[...]}`。
class SchemaEnum extends SchemaNode {
  /// 合法取值列表。
  final List<String> values;

  const SchemaEnum(this.values);

  @override
  Map<String, dynamic> toJsonSchema() => {
        'type': 'string',
        'enum': List<String>.from(values),
      };
}

/// 字符串基础节点。
///
/// 对应 JSON Schema `{"type":"string"}`。弱模型可靠子集（§11.1.1 / §8.1），
/// 配合 [SchemaToGrammar] 的 `string` 通配与 [SchemaParser] 的 `String` 校验。
class SchemaString extends SchemaNode {
  const SchemaString();

  @override
  Map<String, dynamic> toJsonSchema() => {'type': 'string'};
}

/// 数字基础节点。
///
/// 对应 JSON Schema `{"type":"number"}`。仅覆盖整数/小数（弱模型可靠子集），
/// 不引入科学计数法等复杂形态。
class SchemaNumber extends SchemaNode {
  const SchemaNumber();

  @override
  Map<String, dynamic> toJsonSchema() => {'type': 'number'};
}

/// 布尔基础节点。
///
/// 对应 JSON Schema `{"type":"bool"}`，合法取值 `true` / `false`。
class SchemaBool extends SchemaNode {
  const SchemaBool();

  @override
  Map<String, dynamic> toJsonSchema() => {'type': 'bool'};
}

/// 单个字段：包裹子 [SchemaNode] + 描述 + 是否必填。
///
/// 本身不产出独立 JSON Schema 片段（结构归 [SchemaObject] 组织），仅作为
/// [SchemaObject.properties] 的承载单元，携带每字段的可选描述与必填标记。
class SchemaField {
  /// 字段类型节点（[SchemaObject] / [SchemaEnum] / 基础类型经扩展）。
  final SchemaNode node;

  /// 字段说明（写入 JSON Schema 的 `description`，供模型理解语义）。
  final String? description;

  /// 是否必填（[SchemaObject.required] 的权威集合之外，给字段自身一个
  /// 显式标记，便于 [SchemaParser] 单字段校验）。
  final bool required;

  const SchemaField(this.node, {this.description, this.required = false});
}

/// 多选一节点：合法输出为 [options] 中**恰好一个**分支的完整结构。
///
/// 用于 ReAct 工具调用 envelope：多个候选服务（tool）各自有独立的
/// `arguments` 结构，[SchemaUnion] 让采样层在「选 weather 必须填 city」与
/// 「选 web_search 必须填 query」之间二选一，**根治**弱模型在参数必填时仍
/// 输出空 `arguments:{}` 的问题——GBNF/JSON Schema 交替使每个分支的参数
/// 都受各自 schema 约束（含 required）。
///
/// 对应 JSON Schema `{"oneOf":[...]}`（OpenAI/Anthropic 均支持）。
class SchemaUnion extends SchemaNode {
  /// 候选分支（至少 1 个；空则无合法输出，由上层避免构造空 union）。
  final List<SchemaNode> options;

  const SchemaUnion(this.options);

  @override
  Map<String, dynamic> toJsonSchema() => {
        'oneOf': [for (final o in options) o.toJsonSchema()],
      };
}

/// Schema 类型别名（与 [SchemaNode] 同义），用于 [Skill.inputSchema] /
/// [Skill.outputSchema]，强调「这是一份结构契约」。
typedef SchemaSchema = SchemaNode;
