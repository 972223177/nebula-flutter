import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/error/error_mapper.dart';

void main() {
  group('ErrorMapper.map()', () {
    test('200 成功不经过 map（不会被调用，但验证常量存在）', () {
      expect(ErrorMapper.success, equals(200));
    });

    test('1000 BAD_REQUEST 映射为 ServerException', () {
      final exception = ErrorMapper.map(1000, '请求参数错误');
      expect(exception, isA<ServerException>());
      expect(exception.code, equals(1000));
    });

    test('1001 UNAUTHORIZED 映射为 UnauthorizedException', () {
      final exception = ErrorMapper.map(1001, '未认证');
      expect(exception, isA<UnauthorizedException>());
      expect(exception.code, equals(1001));
      expect(exception.message, equals('未认证'));
    });

    test('1002 FORBIDDEN 映射为 ServerException', () {
      final exception = ErrorMapper.map(1002, '无权限');
      expect(exception, isA<ServerException>());
      expect(exception.code, equals(1002));
    });

    test('1003 NOT_FOUND 映射为 ServerException', () {
      final exception = ErrorMapper.map(1003, '资源不存在');
      expect(exception, isA<ServerException>());
      expect(exception.code, equals(1003));
    });

    test('1004 RATE_LIMITED 映射为 RateLimitException', () {
      final exception = ErrorMapper.map(1004, '频率超限');
      expect(exception, isA<RateLimitException>());
      expect(exception.code, equals(1004));
    });

    test('1005 INTERNAL_ERROR 映射为 ServerException', () {
      final exception = ErrorMapper.map(1005, '内部错误');
      expect(exception, isA<ServerException>());
      expect(exception.code, equals(1005));
    });

    test('1101 TOKEN_INVALID 映射为 UnauthorizedException 且消息固定', () {
      final exception = ErrorMapper.map(1101, '原始消息');
      expect(exception, isA<UnauthorizedException>());
      expect(exception.code, equals(1101));
      expect(exception.message, equals('Token 无效'));
    });

    test('1102 TOKEN_EXPIRED 映射为 UnauthorizedException 且消息固定', () {
      final exception = ErrorMapper.map(1102, '原始消息');
      expect(exception, isA<UnauthorizedException>());
      expect(exception.code, equals(1102));
      expect(exception.message, equals('Token 已过期'));
    });

    test('1103 LOGIN_DEVICE_MISMATCH 映射为 UnauthorizedException 且消息固定', () {
      final exception = ErrorMapper.map(1103, '原始消息');
      expect(exception, isA<UnauthorizedException>());
      expect(exception.code, equals(1103));
      expect(exception.message, equals('设备不匹配，请重新登录'));
    });

    test('未知错误码映射为 ServerException', () {
      final exception = ErrorMapper.map(9999, '未知错误');
      expect(exception, isA<ServerException>());
      expect(exception.code, equals(9999));
      expect(exception.message, equals('未知错误'));
    });
  });
}
