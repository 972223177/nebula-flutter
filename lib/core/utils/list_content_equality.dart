import 'dart:async';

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

/// distinctContent 键比对的同步分流阈值（启动链路分析 P1-2 配套）。
///
/// 总键数（行数 × 每行键数）不超过该值时主线程直接比对（微秒级），不再为
/// 每次发射 spawn 一个后台 isolate——启动期 8~16 次重发**即使被去重拦截**
/// 也曾各付一次 spawn + 键序列化往返。超长列表（万级聊天记录）仍走 compute，
/// 避免 O(n) 比对阻塞主线程。
const int kDistinctContentSyncCompareMaxKeys = 2000;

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

// ==========================================================================
// 数据流去重操作符 — 把"列表内容去重"嵌进数据流,发生在源 → 消费者之间
// ==========================================================================
//
// 背景:Drift 的表级 `watch` 在"无关行变更"时会对本查询重发内容相同的列表
// (如聊天会话收到新消息 → bump messages 表 → 会话列表 watchAll 重发相同会话)。
// 此前每个 Notifier 在 stream 回调里手写 [listContentEqualsAsync] 比对 + 单调
// 序号防乱序,样板重复且易漏。这里把去重做成一个可复用的流操作符,消费者只管
// `state = ...`,去重在真正进入 state 之前就完成。
//
// 行为:
// - 首次发射(此前无基线)总是向下游推送;
// - 长度不同 → 必变,直接发射(主线程 O(1) 短路,省一次后台 compute 开销);
// - 长度相等 → 按总键数分流:短列表主线程同步比对(免去每次发射 spawn
//   isolate 的固定开销,启动期 8~16 次重发即使被拦截也照付),超长列表经
//   [compute] 落到后台 worker 逐元素比对,相同则丢弃;
// - 按到达顺序**串行**处理,杜绝并发 compute 导致的乱序 emit 覆盖最新数据。
//
// 约定(同 [listContentEqualsAsync]):[project] 把元素投影为基础可发送键(枚举
// 用 `.index`/`.name`),闭包不跨 isolate,后台只比对纯数据键。

/// 把列表内容去重嵌入 [Stream<List<T>>]:仅当两次发射之间投影内容发生变化时才
/// 向下游推送,否则丢弃本次发射。
extension DistinctContentStream<T> on Stream<List<T>> {
  Stream<List<T>> distinctContent(KeyProjector<T> project) {
    return DistinctContentTransformer<T>(project).bind(this);
  }
}

class DistinctContentTransformer<T> extends StreamTransformerBase<List<T>, List<T>> {
  final KeyProjector<T> _project;

  DistinctContentTransformer(this._project);

  /// 键比对分流（启动链路 P1-2 配套）。
  ///
  /// 总键数不超过 [kDistinctContentSyncCompareMaxKeys] 时主线程同步比对
  /// （免去每次发射 spawn 后台 isolate 的固定开销）；超长列表仍走 [compute]。
  Future<bool> _compareKeysDispatched(
    List<List<Object?>> a,
    List<List<Object?>> b,
  ) async {
    final keyCount = a.isEmpty ? 0 : a.length * a.first.length;
    if (keyCount <= kDistinctContentSyncCompareMaxKeys) {
      return _compareKeys((a, b));
    }
    return compute(_compareKeys, (a, b));
  }

  @override
  Stream<List<T>> bind(Stream<List<T>> stream) {
    late final StreamController<List<T>> controller;
    late final StreamSubscription<List<T>> subscription;

    // 上一次已向下游发出(或接收)的投影键,用于内容比对。
    List<List<Object?>>? lastKeys;
    // 串行化处理链:保证 compute 比对按发射顺序完成,杜绝乱序 emit。
    Future<void>? chain;
    var closed = false;

    void onData(List<T> data) {
      // 投影在主线程完成(闭包不跨 isolate);键为纯数据,可安全发送到后台线程。
      final newKeys = data.map(_project).toList(growable: false);
      // 串行链接:下一个事件的处理必须等待上一个 emit 完成(compute 是异步的)。
      chain = (chain ?? Future<void>.value()).then((_) async {
        if (closed) return;
        final last = lastKeys;
        final changed = last == null ||
            last.length != newKeys.length ||
            !await _compareKeysDispatched(newKeys, last);
        if (closed) return;
        // 无论是否变化,都更新基线为最新快照(内容相同则等价,无需区分)。
        lastKeys = newKeys;
        if (changed) controller.add(data);
      }).catchError((Object e, StackTrace st) {
        if (!closed) controller.addError(e, st);
      });
    }

    controller = StreamController<List<T>>(
      onListen: () {
        subscription = stream.listen(
          onData,
          onError: (Object e, StackTrace st) => controller.addError(e, st),
          onDone: () {
            // 等待串行处理链排空后再关闭,避免丢失最后一个"在途 compute 尚未 add"
            // 的事件(stream 已完成但最后一条的异步比对可能仍未完成)。
            (chain ?? Future<void>.value()).whenComplete(() {
              if (!closed) {
                closed = true;
                controller.close();
              }
            });
          },
        );
      },
      onCancel: () {
        closed = true;
        subscription.cancel();
      },
      onPause: () => subscription.pause(),
      onResume: () => subscription.resume(),
    );
    return controller.stream;
  }
}
