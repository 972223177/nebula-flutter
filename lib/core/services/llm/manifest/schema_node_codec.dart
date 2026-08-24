/// SchemaNode JSON Codec（Skill 动态化 §4.3）。
///
/// 将远程 manifest 下发的 schema JSON（`inputSchema` / `outputSchema`）反序列化为
/// [SchemaNode] 树，供 `ctx.llm.generate(outputSchema:)`（GBNF 约束）与
/// [SchemaParser.parse] 使用；也可反向序列化（内置兜底 manifest 导出用）。
///
/// **wire format 单一事实源 = `SchemaNode.toJsonSchema()` 方言**（`schema_node.dart`）：
/// - object    → `{"type":"object","properties":{...},"required":[...]}`
///   （字段级 `description` 写入对应属性节点）
/// - enum      → `{"type":"string","enum":[...]}`
/// - string    → `{"type":"string"}` / number → `{"type":"number"}` / bool → `{"type":"bool"}`
///   （注意 `bool` 非标准 `boolean`，属本项目方言）
/// - union     → `{"oneOf":[...]}`（仅属性节点内，字段级多选一）
///
/// 与后端 `skill-dynamic-backend.md` §2.4 约定一致，前后端黄金样本逐字段对齐。
///
/// 纯 Dart（core），不依赖 feature 层。
library;

import 'package:nebula_flutter/core/services/llm/manifest/skill_manifest.dart'
    show ManifestParseException;
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// [SchemaNode] JSON 双向编解码。
class SchemaNodeCodec {
  const SchemaNodeCodec._();

  /// 从 JSON 反序列化为 [SchemaNode] 树。
  ///
  /// 仅接受顶层 object（`{"type":"object",...}`）；方言非法（未知 type /
  /// 非 object 顶层 / 非法字段结构）抛 [ManifestParseException]。
  static SchemaObject parseSchema(Object? json) {
    if (json is! Map) {
      throw const ManifestParseException('schema 顶层必须为 object');
    }
    final node = _parseNode(json);
    if (node is! SchemaObject) {
      throw const ManifestParseException('schema 顶层必须为 object');
    }
    return node;
  }

  static SchemaNode _parseNode(Object? json) {
    if (json is! Map) {
      throw const ManifestParseException('schema 节点必须为 object');
    }
    final type = json['type'];
    // union：oneOf 键存在（ReAct envelope 字段级多选一）
    if (json['oneOf'] is List) {
      final options = <SchemaNode>[];
      for (final o in json['oneOf'] as List) {
        options.add(_parseNode(o));
      }
      if (options.isEmpty) {
        throw const ManifestParseException('schema union 至少 1 个分支');
      }
      return SchemaUnion(options);
    }
    return switch (type) {
      'object' => _parseObject(json),
      'string' => _parseStringOrEnum(json),
      'number' => const SchemaNumber(),
      'bool' => const SchemaBool(),
      _ => throw ManifestParseException('未知 schema type: $type'),
    };
  }

  static SchemaObject _parseObject(Map<dynamic, dynamic> json) {
    final props = <String, SchemaField>{};
    final required = <String>[];
    final properties = json['properties'];
    if (properties is Map) {
      properties.forEach((k, v) {
        if (k is! String) {
          throw const ManifestParseException('schema property 名必须为 string');
        }
        final fieldNode = _parseNode(v);
        // 属性节点的 description 属于字段级描述
        final desc = (v is Map) ? (v['description'] as String?) : null;
        final fieldRequired = (v is Map) ? (v['required'] as bool? ?? false) : false;
        props[k] = SchemaField(fieldNode, description: desc, required: fieldRequired);
      });
    }
    final reqList = json['required'];
    if (reqList is List) {
      for (final r in reqList) {
        if (r is String) required.add(r);
      }
    }
    // required 数组权威：同步置各字段 required（构造方保证二者一致）
    for (final k in required) {
      final f = props[k];
      if (f != null) {
        props[k] = SchemaField(f.node, description: f.description, required: true);
      }
    }
    return SchemaObject(properties: props, required: required);
  }

  static SchemaNode _parseStringOrEnum(Map<dynamic, dynamic> json) {
    final enumValues = json['enum'];
    if (enumValues is List) {
      final values = <String>[];
      for (final v in enumValues) {
        if (v is String) values.add(v);
      }
      if (values.isEmpty) {
        throw const ManifestParseException('schema enum 至少 1 个取值');
      }
      return SchemaEnum(values);
    }
    return const SchemaString();
  }
}
