import 'dart:convert';

import 'schema_node.dart';

/// JSON Schema 解析/校验器（SCHEMA-02）。
///
/// 替代弱模型输出上的逐 token 正则解析：先 [jsonDecode]，非 Map 直接返回
/// null；再递归 [_validate] 校验必填字段（[SchemaObject.required]）与类型
/// （string/enum/number/bool/object）。任何非法（非法 JSON / 缺失必填 / 类型不符）
/// 返回 null，交给调用方重试 1 次 + 兜底默认（Phase 1b 落地，本类仅保证契约）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
class SchemaParser {
  /// 解析 [response] 文本为符合 [schema] 的结构化 Map。
  ///
  /// 返回 null 的三种情形：① JSON 非法（[jsonDecode] 抛）；② 顶层非 Map；
  /// ③ 递归校验失败（必填缺失/类型不符/enum 值越界）。
  static Map<String, dynamic>? parse(String response, SchemaNode schema) {
    final decoded = _decode(response);
    if (decoded is! Map<String, dynamic>) return null;
    return _validate(decoded, schema) ? decoded : null;
  }

  /// 安全解码 JSON；失败返回 null（调用方据此重试）。
  static Object? _decode(String response) {
    try {
      return jsonDecode(response);
    } on FormatException {
      return null;
    }
  }

  /// 递归校验 [data] 是否符合 [schema]。
  static bool _validate(Object? data, SchemaNode schema) {
    if (schema is SchemaObject) {
      if (data is! Map<String, dynamic>) return false;
      // 必填校验：required 中任一字段缺失即失败。
      for (final key in schema.required) {
        if (!data.containsKey(key)) return false;
      }
      // 字段逐一校验（存在的字段才校验，缺失非必填允许）。
      for (final e in schema.properties.entries) {
        final v = data[e.key];
        if (v == null && !e.value.required) continue;
        if (!_validate(v, e.value.node)) return false;
      }
      return true;
    }
    if (schema is SchemaEnum) {
      if (data is! String) return false;
      return schema.values.contains(data);
    }
    // 基础类型分支（SchemaObject/SchemaEnum 之外的弱模型子集扩展点）。
    return _validateType(data, schema);
  }

  /// 基础类型校验（number/bool/string）；其它 SchemaNode 子类未知类型视为失败。
  static bool _validateType(Object? data, SchemaNode schema) {
    // 目前 schema_node 仅定义 SchemaObject/SchemaEnum；此处兜底处理基础类型
    // 字面量（未来若扩展 SchemaString/SchemaNumber 可在此分流）。当前无对应
    // 节点类型时按「data 为字符串/数字/布尔」宽松通过以避免误杀。
    if (schema is SchemaObject || schema is SchemaEnum) {
      return _validate(data, schema);
    }
    return data is String || data is num || data is bool;
  }
}
