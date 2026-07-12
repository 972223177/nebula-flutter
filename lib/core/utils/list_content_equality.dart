import 'dart:isolate' show Isolate, ReceivePort, SendPort;

/// 列表内容相等判定(通用,供 Riverpod Notifier 的 state 短路复用)。
///
/// 核心目标:当数据源推送的"新列表"与当前列表内容一致时(典型场景:Drift
/// watch 因其他行变更对本查询重发),跳过 `state=`,避免无关推送造成的整树
/// build 重入。
///
/// 仅比对 [equals] 指定的渲染相关字段(而非全字段 [listEquals]),更贴合
/// "是否需重建"语义;对最常见的"长度不等"(单条新增/删除)走 O(1) 短路,
/// 仅长度相等时才逐元素比对。
///
/// 注意:若数据源每次 emit 都产出全新元素实例(如 Drift),[equals] 必须按
/// 字段判等,不能依赖元素 identity。
bool listContentEquals<T>(
  List<T> a,
  List<T> b, {
  required bool Function(T a, T b) equals,
}) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (!equals(a[i], b[i])) return false;
  }
  return true;
}

/// [listContentEquals] 的异步版本:在后台 isolate 执行逐元素比对,
/// 避免长列表在主 isolate 做 O(n) 比较造成卡顿(等价于在后台线程计算 diff)。
///
/// 适用于列表较长、且数据源可能高频重发的场景(如聊天全量历史)。主 isolate
/// 仅做 O(1) 的长度/identity 预判,真正的逐元素扫描落到后台线程。
///
/// 约束:[equals] 必须是**顶层函数或静态方法**(可跨 isolate 发送),
/// 闭包无法跨 isolate 传递。
typedef ContentEquals<T> = bool Function(T a, T b);

Future<bool> listContentEqualsAsync<T>(
  List<T> a,
  List<T> b, {
  required ContentEquals<T> equals,
}) async {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  // equals 为顶层/静态函数引用,可随消息跨 isolate 发送;逐元素扫描在后台线程。
  final port = ReceivePort();
  Isolate.spawn(
    _compareEntry<T>,
    (port.sendPort, a, b, equals),
  );
  final result = await port.first as bool;
  port.close();
  return result;
}

void _compareEntry<T>((SendPort, List<T>, List<T>, ContentEquals<T>) message) {
  final sendPort = message.$1;
  final a = message.$2;
  final b = message.$3;
  final equals = message.$4;
  var same = true;
  for (int i = 0; i < a.length; i++) {
    if (!equals(a[i], b[i])) {
      same = false;
      break;
    }
  }
  sendPort.send(same);
}
