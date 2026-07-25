// lib/core/services/grpc/http2_error_codes.dart
//
// HTTP/2 GOAWAY/RST_STREAM errorCode 语义化 helper。
//
// 背景：gRPC 客户端底层用 http2 包传输（pub.dev/packages/http2），
// 当连接被服务端 GOAWAY 关闭时，http2 包会抛：
//   `TransportConnectionException(errorCode, 'Connection is being forcefully terminated.')`
// gRPC 包装为 `gRPC Error (code: 2, codeName: UNKNOWN, message: ...)`。
// 用户看到的原始信息晦涩难懂。
//
// 职责：把 HTTP/2 errorCode 翻译为可读中文 + 业务场景分类，让 UI / 监控 / 日志
// 能识别"是服务端主动断开" vs "网络中断" vs "协议错误"。
//
// 语义来源：
// - RFC 7540 Section 7 (HTTP/2 Error Codes)
// - RFC 8441 (HTTP/2 Connect-Extended)
// - pub.dev/packages/http2/lib/src/frames/frame_types.dart
//
// 配套修复：code_review_phase22-27_connection.md §3.0.9 / §5 P0-G3
library;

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

  /// 把 gRPC 抛出的 [error]（含 `gRPC Error (code: 2, codeName: UNKNOWN, message: ...)`)
  /// 解析为 HTTP/2 errorCode。
  ///
  /// 识别方式：匹配 `errorCode: <N>` 模式（gRPC 包内部透传 http2 的 errorCode）。
  /// 不识别时返回 `null`，调用方应走默认错误信息。
  static int? extractErrorCode(Object error) {
    final match = RegExp(r'errorCode:\s*(\d+)').firstMatch(error.toString());
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  /// 把 gRPC 抛出的 [error] 包装为业务可读的"连接被服务端终止"消息。
  ///
  /// 典型返回：
  /// - errorCode=10 → '服务端主动断开连接（HTTP/2 GOAWAY CONNECT_ERROR）'
  /// - errorCode=2  → '服务端内部错误（HTTP/2 GOAWAY INTERNAL_ERROR）'
  /// - 无法解析    → null（调用方走默认错误信息）
  static String? toFriendlyMessage(Object error) {
    final code = extractErrorCode(error);
    if (code == null) return null;
    final desc = describe(code);
    if (desc == null) return null; // noError 不应包装
    return '服务端主动断开连接（HTTP/2 GOAWAY $desc）';
  }
}
