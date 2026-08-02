/// JSON Schema → [SchemaNode] 子集解析器（Phase 10，FC-01）。
///
/// 将服务端 [ServiceDescriptor.inputSchemaJson] / [outputSchemaJson]（自由 JSON
/// Schema 字符串）映射为客户端 [SchemaNode] 结构契约，供 [NebulaService] 暴露
/// [Skill.inputSchema] / [Skill.outputSchema]，并供 Agent 填参与解析。
///
/// 仅支持弱模型可可靠产出的子集（object / enum / string / number / bool）：
/// - `{"type":"object","properties":{...},"required":[...]}` → [SchemaObject]
/// - `{"type":"string","enum":[...]}` → [SchemaEnum]
/// - `{"type":"string"}` → [SchemaString]
/// - `{"type":"number"}` / `{"type":"integer"}` → [SchemaNumber]
/// - `{"type":"boolean"}` → [SchemaBool]
///
/// **不支持的特性**（array / $ref / oneOf / anyOf / nullable 等）→ 回落非结构化
/// 路径，返回可表达兜底节点并标记 `unsupported: true`（上层据此走非结构化处理），
/// **绝不抛异常**（RESEARCH Pitfall 4：服务端 schema 为半可信输入，容错优先）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 解析结果：Schema 节点 + 是否含不支持特性。
class ParsedSchema {
  /// 结构契约节点（[SchemaObject] 等）。
  final SchemaNode node;

  /// 是否含本解析器不支持的特性（array/ref/oneOf 等），已回落非结构化。
  final bool unsupported;

  const ParsedSchema(this.node, {this.unsupported = false});
}

/// 从 JSON Schema **字符串**解析。
///
/// 容错设计：非法 / 空 / 非对象 JSON 一律回落空 [SchemaObject]，不抛异常
/// （RESEARCH Pitfall 4：服务端 schema 为半可信输入）。
ParsedSchema parseJsonSchema(String? jsonSchema) {
  if (jsonSchema == null || jsonSchema.trim().isEmpty) {
    return const ParsedSchema(SchemaObject(properties: {}));
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(jsonSchema);
  } catch (_) {
    // 非法 JSON → 容错回落，不抛异常
    return const ParsedSchema(SchemaObject(properties: {}), unsupported: true);
  }
  if (decoded is! Map) {
    // 非对象顶层 → 回落空对象（标记 unsupported）
    return const ParsedSchema(SchemaObject(properties: {}), unsupported: true);
  }
  return _parseNode(Map<String, dynamic>.from(decoded));
}

/// 递归解析单个 schema 节点。
ParsedSchema _parseNode(Map<String, dynamic> schema) {
  final type = schema['type'];
  switch (type) {
    case 'object':
      return _parseObject(schema);
    case 'string':
      return _parseString(schema);
    case 'number':
    case 'integer':
      return const ParsedSchema(SchemaNumber());
    case 'boolean':
      return const ParsedSchema(SchemaBool());
    default:
      // 无 type / 未知 type / array → 回落空对象并标记 unsupported
      return const ParsedSchema(SchemaObject(properties: {}), unsupported: true);
  }
}

ParsedSchema _parseObject(Map<String, dynamic> schema) {
  var unsupported = false;
  final props = <String, SchemaField>{};
  final requiredList = <String>[];

  final rawRequired = schema['required'];
  if (rawRequired is List) {
    for (final r in rawRequired) {
      if (r is String) requiredList.add(r);
    }
  }

  final rawProps = schema['properties'];
  if (rawProps is Map) {
    rawProps.forEach((key, value) {
      if (value is Map) {
        final childSchema = Map<String, dynamic>.from(value);
        final child = _parseNode(childSchema);
        if (child.unsupported) unsupported = true;
        final desc = childSchema['description'];
        props[key] = SchemaField(
          child.node,
          description: desc is String ? desc : null,
          required: requiredList.contains(key),
        );
      } else {
        // 属性非对象（异常）→ 回落 string 字段
        unsupported = true;
        props[key] = SchemaField(
          const SchemaString(),
          required: requiredList.contains(key),
        );
      }
    });
  }

  return ParsedSchema(
    SchemaObject(properties: props, required: requiredList),
    unsupported: unsupported,
  );
}

ParsedSchema _parseString(Map<String, dynamic> schema) {
  final rawEnum = schema['enum'];
  if (rawEnum is List && rawEnum.isNotEmpty) {
    final values = <String>[];
    var allStrings = true;
    for (final v in rawEnum) {
      if (v is String) {
        values.add(v);
      } else {
        allStrings = false;
      }
    }
    if (allStrings && values.isNotEmpty) {
      return ParsedSchema(SchemaEnum(values));
    }
  }
  return const ParsedSchema(SchemaString());
}
