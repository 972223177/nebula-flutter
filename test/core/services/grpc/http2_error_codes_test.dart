// test/core/services/grpc/http2_error_codes_test.dart
//
// P0-G3: Http2ErrorCode helper 单测。
// - describe 翻译正确
// - extractErrorCode 从 gRPC 错误字符串解析
// - toFriendlyMessage 包装为业务可读文案
// - 不可识别的错误返回 null（不污染默认行为）

import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/http2_error_codes.dart';

void main() {
  group('Http2ErrorCode.describe', () {
    test('noError 返回 null（不包装）', () {
      expect(Http2ErrorCode.describe(Http2ErrorCode.noError), isNull);
    });

    test('CONNECT_ERROR (10) 返回 CONNECT 错误文案', () {
      final desc = Http2ErrorCode.describe(Http2ErrorCode.connectError);
      expect(desc, isNotNull);
      expect(desc, contains('CONNECT'));
      expect(desc, contains('异常断开'));
    });

    test('INTERNAL_ERROR (2) 返回服务端内部错误文案', () {
      final desc = Http2ErrorCode.describe(Http2ErrorCode.internalError);
      expect(desc, contains('服务端'));
      expect(desc, contains('重试'));
    });

    test('ENHANCE_YOUR_CALM (11) 提示请求过快', () {
      final desc = Http2ErrorCode.describe(Http2ErrorCode.enhanceYourCalm);
      expect(desc, contains('请求过快'));
    });

    test('未知 errorCode 返回 未知错误(<code>)', () {
      expect(Http2ErrorCode.describe(99), equals('未知错误(99)'));
      expect(Http2ErrorCode.describe(-1), equals('未知错误(-1)'));
    });

    test('所有 RFC 7540/8441 错误码 0~13 都有描述', () {
      for (int code = 0; code <= 13; code++) {
        final desc = Http2ErrorCode.describe(code);
        // 0 是 noError，返回 null；其他必须有非空描述
        if (code == Http2ErrorCode.noError) {
          expect(desc, isNull, reason: 'code=$code 应返回 null');
        } else {
          expect(desc, isNotNull, reason: 'code=$code 必须有描述');
          expect(desc, isNotEmpty, reason: 'code=$code 描述不能为空');
        }
      }
    });
  });

  group('Http2ErrorCode.extractErrorCode', () {
    test('从 gRPC 错误字符串解析 errorCode=10', () {
      const raw = 'gRPC Error (code: 2, codeName: UNKNOWN, '
          'message: HTTP/2 error: Connection error: Connection is being '
          'forcefully terminated. (errorCode: 10), details: null, ...)';
      expect(Http2ErrorCode.extractErrorCode(raw), equals(10));
    });

    test('从 gRPC 错误字符串解析 errorCode=2', () {
      const raw = 'gRPC Error (code: 2, codeName: UNKNOWN, '
          'message: HTTP/2 error: ... (errorCode: 2), ...)';
      expect(Http2ErrorCode.extractErrorCode(raw), equals(2));
    });

    test('不可识别的字符串返回 null', () {
      const raw = 'Some other error message without errorCode';
      expect(Http2ErrorCode.extractErrorCode(raw), isNull);
    });

    test('非字符串错误对象（Exception）toString 后也能解析', () {
      final err = Exception(
        'gRPC Error (... (errorCode: 11), ...)',
      );
      expect(Http2ErrorCode.extractErrorCode(err), equals(11));
    });
  });

  group('Http2ErrorCode.toFriendlyMessage', () {
    test('errorCode=10 包装为"服务端主动断开连接（HTTP/2 GOAWAY CONNECT 错误…）"', () {
      const raw = 'gRPC Error (code: 2, codeName: UNKNOWN, '
          'message: HTTP/2 error: ... (errorCode: 10), ...)';
      final msg = Http2ErrorCode.toFriendlyMessage(raw);
      expect(msg, isNotNull);
      expect(msg, contains('服务端主动断开连接'));
      expect(msg, contains('HTTP/2 GOAWAY'));
      expect(msg, contains('CONNECT'));
    });

    test('errorCode=2 包装为"服务端主动断开连接（HTTP/2 GOAWAY 服务端内部错误…）"', () {
      const raw = 'gRPC Error (... (errorCode: 2), ...)';
      final msg = Http2ErrorCode.toFriendlyMessage(raw);
      expect(msg, isNotNull);
      expect(msg, contains('服务端主动断开连接'));
      expect(msg, contains('HTTP/2 GOAWAY'));
      expect(msg, contains('服务端内部错误'));
    });

    test('noError (0) 返回 null（正常关闭不应包装）', () {
      const raw = 'gRPC Error (... (errorCode: 0), ...)';
      expect(Http2ErrorCode.toFriendlyMessage(raw), isNull);
    });

    test('无法解析 errorCode 时返回 null（不污染默认错误信息）', () {
      const raw = 'Some random error without errorCode pattern';
      expect(Http2ErrorCode.toFriendlyMessage(raw), isNull);
    });
  });

  // 真实场景回归：用户在 §3.0.9 提供的 20:49:57.720 日志
  group('§3.0.9 真实日志回归', () {
    test('用户实测日志中的错误能被正确包装', () {
      const userLog = 'gRPC Error (code: 2, codeName: UNKNOWN, message: '
          'HTTP/2 error: Connection error: Connection is being forcefully '
          'terminated. (errorCode: 10), details: null, rawResponse: null, '
          'trailers: {})';
      final friendly = Http2ErrorCode.toFriendlyMessage(userLog);
      expect(friendly, isNotNull);
      // 关键断言：用户看到的不再是原始 "gRPC Error (code: 2, codeName: UNKNOWN...)"
      // 而是 "服务端主动断开连接（HTTP/2 GOAWAY CONNECT 错误（异常断开，常见于
      // 服务端协议层主动终止））"
      expect(friendly, isNot(equals(userLog)),
          reason: '必须把晦涩 gRPC Error 包装为可读中文');
      expect(friendly!.length, lessThan(userLog.length * 2),
          reason: '包装后不应比原信息长太多（避免 UI 撑爆）');
    });
  });
}
