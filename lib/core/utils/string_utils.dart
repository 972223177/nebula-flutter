/// String? 非空判断工具。
///
/// 所有检查 String? 是否为"有意义内容"的地方统一使用此工具，
/// 避免只用 `!= null` 遗漏空串（"" 也是无意义值）。
///
/// 使用示例：
/// ```dart
/// if (isNonEmpty(friend?.display)) return friend!.display;
/// ```
///
/// 若自动补全未索引，手动 import:
/// ```dart
/// import 'package:nebula_flutter/core/utils/string_utils.dart';
/// ```
library;

/// 字符串是否有实质内容（非 null 且非空）。
///
/// `null` → `false`
/// `""`   → `false`
/// `" "`  → `true`（空格算有内容，调用方按需 trim）
/// `"a"`  → `true`
bool isNonEmpty(String? s) => s != null && s.isNotEmpty;
