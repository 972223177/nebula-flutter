import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_host_resolver.dart';

void main() {
  group('GrpcHostResolver', () {
    late GrpcHostResolver resolver;

    setUp(() {
      resolver = GrpcHostResolver();
    });

    test('resolve 返回 host:port 格式（不含 URI scheme）', () {
      final addr = resolver.resolve();
      expect(addr.contains(':'), isTrue);
      expect(addr.startsWith('http://'), isFalse);
    });

    test('resolve 默认端口为 9090', () {
      final addr = resolver.resolve();
      expect(addr.endsWith(':9090'), isTrue);
    });

    test('setCustomHost 后 resolve 返回自定义地址', () {
      resolver.setCustomHost('192.168.1.100');
      final addr = resolver.resolve();
      expect(addr, equals('192.168.1.100:9090'));
    });

    test('setCustomHost 后覆盖平台默认值', () {
      resolver.setCustomHost('10.0.0.1');
      final addr = resolver.resolve();
      expect(addr, equals('10.0.0.1:9090'));
    });

    test('多次 setCustomHost 使用最新设置', () {
      resolver.setCustomHost('first.com');
      resolver.setCustomHost('second.com');
      expect(resolver.resolve(), equals('second.com:9090'));
    });

    test('setCustomHost 后使用自定义地址', () {
      resolver.setCustomHost('custom.com');
      expect(resolver.resolve(), equals('custom.com:9090'));
    });
  });
}
