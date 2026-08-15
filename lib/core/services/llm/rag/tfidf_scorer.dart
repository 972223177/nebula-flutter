import 'dart:isolate';
import 'dart:math';

/// 纯函数 TF-IDF 打分模块（B3-2）。
///
/// 刻意只依赖 [dart:math]，不 import 任何含原生绑定的重依赖，使本模块可被
/// `Isolate.run` 在子 isolate 中安全调用——避免加载 llamadart 等原生库图。
///
/// 设计要点：
/// - [tokenizeText] / [computeTfidfScores] 均为无副作用纯函数，输入可序列化
///   （[List<String>]），输出可序列化（[List<double>]），满足跨 isolate 边界传递。
/// - 计算与 [DynamicContextSelector] 原有逻辑同构，仅把入参从 [MessageModel]
///   列表改为已抽取的文本列表，职责更单一、可独立单测。

/// 分词：英文/数字按词切分小写；中文相邻字符 bigram。
List<String> tokenizeText(String text) {
  final tokens = <String>[];
  for (final m in RegExp(r'\w+').allMatches(text.toLowerCase())) {
    tokens.add(m.group(0)!);
  }
  final han = text.runes
      .where((r) => r >= 0x4E00 && r <= 0x9FFF)
      .toList(growable: false);
  for (var i = 0; i + 1 < han.length; i++) {
    tokens.add(String.fromCharCodes([han[i], han[i + 1]]));
  }
  return tokens;
}

/// 计算每条文本的代表分（词频 × IDF 求和）。
///
/// [texts] 为已抽取的消息纯文本列表（顺序即消息顺序）。返回的 [List<double>]
/// 长度与 [texts] 一致，第 i 项对应第 i 条文本。可在子 isolate 调用，不触达
/// 任何 IO 或原生资源。
List<double> computeTfidfScores(List<String> texts) {
  final n = texts.length;
  final tokenLists = texts.map(tokenizeText).toList();
  final df = <String, int>{};
  for (final tokens in tokenLists) {
    final uniq = <String>{}..addAll(tokens);
    for (final t in uniq) {
      df[t] = (df[t] ?? 0) + 1;
    }
  }
  final scores = <double>[];
  for (final tokens in tokenLists) {
    if (tokens.isEmpty) {
      scores.add(0);
      continue;
    }
    final tf = <String, double>{};
    for (final t in tokens) {
      tf[t] = (tf[t] ?? 0) + 1;
    }
    var s = 0.0;
    tf.forEach((t, c) {
      final idf = log((n + 1) / (1 + (df[t] ?? 0)));
      s += (c / tokens.length) * idf;
    });
    scores.add(s);
  }
  return scores;
}

/// 在子 isolate 中计算 TF-IDF 分数（B3-2）。
///
/// 顶层函数确保 [Isolate.run] 的闭包只捕获可序列化的 [texts]（[List<String>]），
/// 不会连带捕获任何实例状态（否则会触发 `Illegal argument in isolate message`）。
/// 调用方 `await` 其结果即可，与 [computeTfidfScores] 语义完全一致。
Future<List<double>> computeTfidfScoresOnIsolate(List<String> texts) =>
    Isolate.run(() => computeTfidfScores(texts));
