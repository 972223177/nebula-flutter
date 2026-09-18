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

  // ── 内置默认服务器（真机免手工配置）──
  group('GrpcHostResolver 内置默认服务器', () {
    late GrpcHostResolver resolver;

    setUp(() {
      resolver = GrpcHostResolver();
    });

    test('内置默认地址为 116.196.96.146（可用 dart-define 覆盖）', () {
      // 无 --dart-define=NEBULA_GRPC_HOST 时锁定该默认值
      expect(GrpcHostResolver.builtinDefaultHost, equals('116.196.96.146'));
    });

    test('真机未配置 custom host → 使用内置默认地址（不再回落 localhost）', () {
      resolver.markAsMobile();
      resolver.isPhysicalDevice = true;

      expect(
        resolver.resolve(),
        equals('${GrpcHostResolver.builtinDefaultHost}:9090'),
      );
    });

    test('设备检测超时（isPhysicalDevice=null）→ 同样使用内置默认地址', () {
      resolver.markAsMobile();
      // isPhysicalDevice 保持 null（检测超时/未识别）
      expect(
        resolver.resolve(),
        equals('${GrpcHostResolver.builtinDefaultHost}:9090'),
      );
    });

    test('桌面端（非移动平台）→ 仍回落 localhost，不受内置默认影响', () {
      // 不调用 markAsMobile()，_isMobile 保持 false
      expect(resolver.resolve(), equals('localhost:9090'));
    });

    test('custom host 优先于内置默认（含端口原样保留）', () {
      resolver.markAsMobile();
      resolver.isPhysicalDevice = true;
      resolver.setCustomHost('192.168.1.5:8888');

      expect(resolver.resolve(), equals('192.168.1.5:8888'));
    });
  });

  // ── 打包构建（profile/release）全平台内置默认 ──
  group('GrpcHostResolver 打包构建默认地址', () {
    test('非 debug 构建 → 桌面端也使用内置默认地址', () {
      // 测试宿主为 macOS 桌面：isDebugMode=false 即 profile/release 打包行为
      final r = GrpcHostResolver(isDebugMode: false);

      expect(
        r.resolve(),
        equals('${GrpcHostResolver.builtinDefaultHost}:9090'),
        reason: 'macOS profile 包装机后不应回落 localhost',
      );
    });

    test('非 debug 构建 + 移动真机 → 内置默认地址', () {
      final r = GrpcHostResolver(isDebugMode: false)
        ..markAsMobile()
        ..isPhysicalDevice = true;

      expect(
        r.resolve(),
        equals('${GrpcHostResolver.builtinDefaultHost}:9090'),
      );
    });

    test('非 debug 构建下 custom host 仍最高优先', () {
      final r = GrpcHostResolver(isDebugMode: false)
        ..setCustomHost('10.0.0.9:1234');

      expect(r.resolve(), equals('10.0.0.9:1234'));
    });

    test('debug 桌面 → 仍回落 localhost（本地开发不受影响）', () {
      final r = GrpcHostResolver(isDebugMode: true);

      expect(r.resolve(), equals('localhost:9090'));
    });
  });
}
