import 'package:flutter/foundation.dart' show compute;

/// 列表内容相等判定(通用,供 Riverpod Notifier 的 state 短路复用)。
///
/// 核心目标:当数据源推送的"新列表"与当前列表内容一致时(典型场景:Drift
/// watch 因其他行变更对本查询重发),跳过 `state=`,避免无关推送造成的整树
/// build 重入。
///
/// 仅比对 [project] 投影出的"渲染相关相等键"(而非全字段 [listEquals]),更贴合
/// "是否需重建"语义;对最常见的"长度不等"(单条新增/删除)走 O(1) 短路,
/// 仅长度相等时才逐元素比对。
///
/// [project] 把元素投影为可比较的键列表(建议只用基础可发送类型:String/num/
/// bool;枚举请用 `.index`/`.name`,以保证异步版本能安全跨 isolate)。
typedef KeyProjector<T> = List<Object?> Function(T item);

bool listContentEquals<T>(
  List<T> a,
  List<T> b, {
  required KeyProjector<T> project,
}) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!_keysEqual(project(a[i]), project(b[i]))) return false;
  }
  return true;
}

/// [listContentEquals] 的异步版本:逐元素比对经官方 [compute] 落到后台 worker
/// 线程,避免长列表在主 isolate 做 O(n) 比较造成卡顿(等价于在后台线程计算 diff)。
///
/// 适用于列表较长、且数据源可能高频重发的场景(如聊天全量历史)。流程:
/// 1. 主 isolate 仅做 O(1) 的长度/identity 预判;
/// 2. 主 isolate 把每个元素经 [project] 投影为基础键列表(轻量字段提取,闭包
///    不跨 isolate);
/// 3. 真正的逐元素键比对在后台线程执行(web 平台由 [compute] 自动降级为同线程)。
///
/// 之所以"投影成键"而非"直接把判等函数发到后台":[compute] 跨 isolate 会擦除
/// 泛型,携带 `bool Function(T,T)` 这类带具体参数类型的函数会因函数参数逆变
/// 在运行时报 subtype 错误;投影成纯数据键后可安全发送且保持通用性。
Future<bool> listContentEqualsAsync<T>(
  List<T> a,
  List<T> b, {
  required KeyProjector<T> project,
}) async {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  // 投影在主线程完成(闭包不跨 isolate);键为纯数据,可安全发送到后台线程。
  final ak = a.map(project).toList(growable: false);
  final bk = b.map(project).toList(growable: false);
  return compute(_compareKeys, (ak, bk));
}

bool _compareKeys((List<List<Object?>>, List<List<Object?>>) payload) {
  final a = payload.$1;
  final b = payload.$2;
  for (int i = 0; i < a.length; i++) {
    if (!_keysEqual(a[i], b[i])) return false;
  }
  return true;
}

bool _keysEqual(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
