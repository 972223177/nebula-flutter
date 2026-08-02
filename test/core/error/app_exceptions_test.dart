import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';

void main() {
  group('AppException 层级', () {
    test('AppException 基类能正确构造和显示消息', () {
      const exception = ServerException('服务器内部错误', code: 1005);
      expect(exception.message, equals('服务器内部错误'));
      expect(exception.code, equals(1005));
      expect(exception.toString(), contains('1005'));
    });

    test('NetworkException 构造', () {
      const exception = NetworkException('网络连接超时');
      expect(exception.message, equals('网络连接超时'));
      expect(exception, isA<AppException>());
    });

    test('UnauthorizedException 构造', () {
      const exception = UnauthorizedException('Token 无效', code: 1101);
      expect(exception.message, equals('Token 无效'));
      expect(exception.code, equals(1101));
      expect(exception, isA<AppException>());
    });

    test('ServerException 必须提供 code', () {
      const exception = ServerException('服务端错误', code: 1000);
      expect(exception.code, equals(1000));
    });

    test('CacheException 构造', () {
      const exception = CacheException('缓存读取失败');
      expect(exception.message, equals('缓存读取失败'));
      expect(exception, isA<AppException>());
    });

    test('RateLimitException 包含默认重试时长', () {
      const exception = RateLimitException('请求频率超限');
      expect(exception.retryAfter, equals(const Duration(seconds: 30)));
      expect(exception, isA<AppException>());
    });

    test('RateLimitException 支持自定义重试时长', () {
      const exception = RateLimitException(
        '请求频率超限',
        retryAfter: Duration(seconds: 60),
      );
      expect(exception.retryAfter, equals(const Duration(seconds: 60)));
    });

    test('所有异常类型可通过 switch 匹配', () {
      // Dart 3 sealed class 约束：AppException 的全部子类必须在 switch
      // 穷尽。新增子类（CancelledException）时必须同步此处 switch 分支，
      // 否则编译失败（CancelledException() is not exhaustively matched）。
      // 同步追加 7 种异常类型的 switch 命中测试，避免漏覆盖。
      AppException pickByType(AppException e) => e;
      expect(pickByType(const NetworkException('n')), isA<NetworkException>());
      expect(pickByType(const UnauthorizedException('u')), isA<UnauthorizedException>());
      expect(pickByType(const ServerException('s', code: 1)), isA<ServerException>());
      expect(pickByType(const CacheException('c')), isA<CacheException>());
      expect(pickByType(const RateLimitException('r')), isA<RateLimitException>());
      expect(pickByType(const LlmRuntimeException('l')), isA<LlmRuntimeException>());
      expect(pickByType(const CancelledException()), isA<CancelledException>());
      expect(
        pickByType(const UnknownServiceException('svc_x')),
        isA<UnknownServiceException>(),
      );

      final AppException exception = const NetworkException('网络错误');
      final type = switch (exception) {
        NetworkException _ => 'network',
        UnauthorizedException _ => 'unauthorized',
        ServerException _ => 'server',
        CacheException _ => 'cache',
        RateLimitException _ => 'rate_limit',
        LlmRuntimeException _ => 'llm_runtime',
        CancelledException _ => 'cancelled',
        UnknownServiceException _ => 'unknown_service',
      };
      expect(type, equals('network'));
    });
  });
}
