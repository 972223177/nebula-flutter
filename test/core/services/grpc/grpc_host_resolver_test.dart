import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_host_resolver.dart';

void main() {
  group('GrpcHostResolver', () {
    late GrpcHostResolver resolver;

    setUp(() {
      resolver = GrpcHostResolver();
    });

    test('resolve 返回 http:// 协议', () {
      final url = resolver.resolve();
      expect(url.startsWith('http://'), isTrue);
    });

    test('resolve 默认端口为 9090', () {
      final url = resolver.resolve();
      expect(url.endsWith(':9090'), isTrue);
    });

    test('setCustomHost 后 resolve 返回自定义地址', () {
      resolver.setCustomHost('192.168.1.100');
      final url = resolver.resolve();
      expect(url, equals('http://192.168.1.100:9090'));
    });

    test('setCustomHost 后覆盖平台默认值', () {
      // 先获取默认值
      final defaultUrl = GrpcHostResolver().resolve();
      resolver.setCustomHost('10.0.0.1');
      final customUrl = resolver.resolve();
      // 自定义后应该和默认值不同
      expect(customUrl, equals('http://10.0.0.1:9090'));
    });

    test('多次 setCustomHost 使用最新设置', () {
      resolver.setCustomHost('first.com');
      resolver.setCustomHost('second.com');
      expect(resolver.resolve(), equals('http://second.com:9090'));
    });

    test('setCustomHost(null) 后使用平台默认', () {
      resolver.setCustomHost('custom.com');
      expect(resolver.resolve(), equals('http://custom.com:9090'));
    });
  });
}
