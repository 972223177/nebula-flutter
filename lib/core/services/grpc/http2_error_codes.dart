// lib/core/services/grpc/http2_error_codes.dart
//
// HTTP/2 GOAWAY/RST_STREAM errorCode 语义化 helper。
//
// 背景：gRPC 客户端底层用 http2 包传输（pub.dev/packages/http2）。
// 连接/流被终止时，http2 包按场景抛不同异常，经 dart-grpc 透传或包装后
// 冒泡到 GrpcIsolate._onError：
//
// 1) 连接级 GOAWAY（服务端 graceful/强制关闭连接）：
//    http2 抛 `TransportConnectionException(errorCode, msg)`（其 toString
//    不含 `errorCode:` 文本），dart-grpc 再包一层 `GrpcError`。
// 2) 单流 RST_STREAM（某条 stream 被对端重置）：
//    http2 抛 `StreamTransportException('Stream was terminated by peer
//    (errorCode: N).')`，其 toString **含 `errorCode: N` 文本**，N 来自
//    RST_STREAM 帧，与 GOAWAY 无关。
// 3) 业务/协议错误：dart-grpc 直接抛 `GrpcError(code, codeName, message)`，
//    其 toString 形如 `gRPC Error (code: 14, codeName: UNAVAILABLE, ...)`，
//    不含 `errorCode:` 字段。
//
// 历史坑（已修正）：旧实现把"能正则匹配到 errorCode"一律写成
// "服务端主动断开连接（HTTP/2 GOAWAY ...）"，但实际匹配到的只是 RST_STREAM
// 的 errorCode，且忽略了最常见的 GrpcError，导致① RST_STREAM 被谎报为
// GOAWAY（方向反了）②绝大多数 gRPC 错误无法友好化。现按异常类型分流。
//
// 职责：把上述异常翻译为可读中文 + 业务场景分类，让 UI / 监控 / 日志
// 能识别"是服务端主动断开" vs "流被重置" vs "网络中断" vs "协议错误"。
//
// 语义来源：
// - RFC 7540 Section 7 (HTTP/2 Error Codes)
// - RFC 8441 (HTTP/2 Connect-Extended)
// - pub.dev/packages/http2/lib/src/frames/frame_types.dart
// - pub.dev/packages/http2/lib/src/streams/stream_handler.dart (_handleRstFrame)
// - pub.dev/packages/http2/lib/src/connection.dart (_terminate)
//
// 配套修复：code_review_phase22-27_connection.md §3.0.9 / §5 P0-G3
library;

import 'package:grpc/grpc.dart' as grpc;
import 'package:http2/http2.dart' as http2;

/// HTTP/2 errorCode 静态常量（与 http2 包 `ErrorCode` 类完全等价）。
class Http2ErrorCode {
  Http2ErrorCode._();

  /// 0 — 正常关闭（GOAWAY 携带此 code 表示 graceful shutdown）
  static const int noError = 0;

  /// 1 — 协议错误（HTTP/2 帧格式不合法 / 状态机违规）
  static const int protocolError = 1;

  /// 2 — 服务端内部错误（一般重试可恢复）
  static const int internalError = 2;

  /// 3 — 流控制错误（超过 connection-level flow control 限制）
  static const int flowControlError = 3;

  /// 4 — SETTINGS 帧超时（peer 响应太慢）
  static const int settingsTimeout = 4;

  /// 5 — 流已关闭（在已关闭的流上发数据）
  static const int streamClosed = 5;

  /// 6 — 帧大小错误（FRAME_SIZE 超过最大值）
  static const int frameSizeError = 6;

  /// 7 — 服务端拒绝流（典型：服务端过载，错误码就是 REFUSED_STREAM）
  static const int refusedStream = 7;

  /// 8 — 服务端主动取消（与客户端 CANCEL 对称）
  static const int cancel = 8;

  /// 9 — HPACK 压缩错误
  static const int compressionError = 9;

  /// 10 — CONNECT 错误（**HTTP/2 给 proxy CONNECT 专用**，直连场景不应出现）。
  /// 实际场景：某些 gRPC server 在自定义错误处理里误用此 code 表示
  /// "服务不可用 / 主动断开连接"，需配合服务端排查。
  static const int connectError = 10;

  /// 11 — 服务端要求客户端降低请求速率（典型：连接太多 / 请求太频繁）。
  /// 可恢复：建议降低并发 + 退避重试。
  static const int enhanceYourCalm = 11;

  /// 12 — TLS 不够安全
  static const int inadequateSecurity = 12;

  /// 13 — 服务端要求 HTTP/1.1（HTTP/2 协商失败）
  static const int http11Required = 13;

  /// 把 HTTP/2 errorCode 翻译为可读中文描述。
  ///
  /// [code] 0~13 标准 HTTP/2 error code；超过此范围返回 `未知错误(<code>)`。
  ///
  /// 返回 `null` 当 code == noError（0），表示正常关闭，调用方可忽略。
  static String? describe(int code) => switch (code) {
        noError => null,
        protocolError => '协议错误（HTTP/2 帧格式或状态机违规）',
        internalError => '服务端内部错误（一般重试可恢复）',
        flowControlError => '流控制错误（超过 connection-level 限制）',
        settingsTimeout => 'SETTINGS 超时（peer 响应过慢）',
        streamClosed => '流已关闭（在已关闭的流上发数据）',
        frameSizeError => '帧大小错误（FRAME_SIZE 超过最大）',
        refusedStream => '服务端拒绝流（典型：服务端过载）',
        cancel => '服务端主动取消',
        compressionError => 'HPACK 压缩错误',
        connectError =>
          'CONNECT 错误（异常断开，常见于服务端协议层主动终止）',
        enhanceYourCalm => '请求过快（服务端要求降低速率）',
        inadequateSecurity => '安全等级不足',
        http11Required => '需要 HTTP/1.1（HTTP/2 协商失败）',
        _ => '未知错误($code)',
      };

  /// 从 gRPC 抛出的 [error] 中解析 HTTP/2 errorCode。
  ///
  /// 注意：gRPC 包与 http2 包里**只有 RST_STREAM 路径的
  /// `StreamTransportException`** 其 toString 含 `errorCode: <N>` 文本
  /// （`Stream was terminated by peer (errorCode: N).`），连接级 GOAWAY 的
  /// `TransportConnectionException` 与业务 `GrpcError` 均不含此文本。
  /// 故本方法实际只解析 RST_STREAM 的 errorCode，调用方须据此区分帧类型，
  /// 不可一律当作 GOAWAY。
  ///
  /// 不识别时返回 `null`，调用方应走默认错误信息或按其他异常类型处理。
  static int? extractErrorCode(Object error) {
    final match = RegExp(r'errorCode:\s*(\d+)').firstMatch(error.toString());
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  /// 把 gRPC 抛出的 [error] 包装为业务可读消息。
  ///
  /// 按异常类型分流（避免旧实现"有 errorCode 就当 GOAWAY"的误报）：
  /// - [GrpcError]：gRPC 规范化错误，用其 `codeName` + `message` 友好化
  ///   （最常见，含 UNAVAILABLE / INTERNAL / 自定义 code）。
  /// - `StreamTransportException`：RST_STREAM 单流重置，用 [describe] 翻译
  ///   其 errorCode，文案显式标注 RST_STREAM（非 GOAWAY）。
  /// - `TransportConnectionException`：连接级 GOAWAY 终止，标注"服务端主动
  ///   断开连接（HTTP/2 GOAWAY）"（其 toString 不含 errorCode 文本，不臆测 code）。
  /// - 其他：返回 null，调用方走默认错误信息。
  static String? toFriendlyMessage(Object error) {
    // 优先用 `is` 做类型分流（类型安全、不依赖类名字符串）。三类异常均来自
    // http2 / grpc 公开包，import 已声明，可直接判断。
    // 字符串 fallback 仅作兜底（万一 http2 未来改类名，仍能靠 RST_STREAM 文本
    // 与 GrpcError 的 codeName 兜底，不静默丢消息）。
    final typeName = error.runtimeType.toString();

    // 1) gRPC 规范化错误（最常见，直接带 codeName / message）。
    if (error is grpc.GrpcError) {
      // GrpcError.codeName 在 grpc 包里声明为非空（analyzer 保证），直接用。
      final name = error.codeName;
      // GrpcError.message 运行时可为 null（如 GrpcError.internal()），用 ?? ''
      // 兜底。analyzer 对可空字段的 ?? 误报 dead_null_aware_expression，保留
      // 运行时 null 安全。
      // ignore: dead_null_aware_expression
      final msg = error.message ?? '';
      if (msg.isNotEmpty) {
        return 'gRPC 服务错误（$name）：$msg';
      }
      return 'gRPC 服务错误（$name）';
    } else if (typeName == 'GrpcError') {
      // 类名兜底层：http2 未来改名时仍能友好化（runtimeType 名即类名）。
      final grpcErr = error as grpc.GrpcError;
      final name = grpcErr.codeName;
      // ignore: dead_null_aware_expression
      final msg = grpcErr.message ?? '';
      if (msg.isNotEmpty) {
        return 'gRPC 服务错误（$name）：$msg';
      }
      return 'gRPC 服务错误（$name）';
    }

    // 2) RST_STREAM：单条流被对端重置，errorCode 来自 RST_STREAM 帧。
    if (error is http2.StreamTransportException) {
      final code = extractErrorCode(error);
      final desc = code == null ? null : describe(code);
      if (desc != null) {
        return '数据流被服务端重置（HTTP/2 RST_STREAM $desc）';
      }
      return '数据流被服务端重置（HTTP/2 RST_STREAM）';
    } else if (typeName == 'StreamTransportException') {
      final code = extractErrorCode(error);
      final desc = code == null ? null : describe(code);
      if (desc != null) {
        return '数据流被服务端重置（HTTP/2 RST_STREAM $desc）';
      }
      return '数据流被服务端重置（HTTP/2 RST_STREAM）';
    }

    // 3) 连接级 GOAWAY 终止（TransportConnectionException）。其 toString 不含
    //    errorCode 文本，无法安全取 code，仅标注连接级主动断开。
    if (error is http2.TransportConnectionException) {
      return '服务端主动断开连接（HTTP/2 GOAWAY）';
    } else if (typeName == 'TransportConnectionException') {
      return '服务端主动断开连接（HTTP/2 GOAWAY）';
    }

    // 4) 其他（如 ProtocolException / 底层 IO 错误）不友好化。
    return null;
  }
}
