import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/router/app_router.dart';

void main() {
  group('platformPage 平台感知路由工厂', () {
    const key = ValueKey<String>('test');
    const child = Placeholder();

    Future<void> withPlatform(
      TargetPlatform? platform,
      void Function() body,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    test('iOS 应返回 CupertinoPage', () async {
      await withPlatform(TargetPlatform.iOS, () {
        final page = platformPage(
          key: key,
          child: child,
          name: '/x',
        );
        expect(page, isA<CupertinoPage<void>>());
      });
    });

    test('macOS 应返回 CupertinoPage（触控板返回手势）', () async {
      await withPlatform(TargetPlatform.macOS, () {
        final page = platformPage(
          key: key,
          child: child,
          name: '/x',
        );
        expect(page, isA<CupertinoPage<void>>());
      });
    });

    test('Android 应返回 MaterialPage（保留系统预测返回）', () async {
      await withPlatform(TargetPlatform.android, () {
        final page = platformPage(
          key: key,
          child: child,
          name: '/x',
        );
        expect(page, isA<MaterialPage<void>>());
      });
    });

    test('Windows 应返回 MaterialPage（主题 FadeThrough）', () async {
      await withPlatform(TargetPlatform.windows, () {
        final page = platformPage(
          key: key,
          child: child,
          name: '/x',
        );
        expect(page, isA<MaterialPage<void>>());
      });
    });

    test('Linux 应返回 MaterialPage（主题 FadeThrough）', () async {
      await withPlatform(TargetPlatform.linux, () {
        final page = platformPage(
          key: key,
          child: child,
          name: '/x',
        );
        expect(page, isA<MaterialPage<void>>());
      });
    });

    test('page 透传 key / child / arguments', () async {
      await withPlatform(TargetPlatform.macOS, () {
        const extra = 'payload';
        final page = platformPage(
          key: key,
          child: child,
          name: '/x',
          arguments: extra,
        ) as CupertinoPage<void>;
        expect(page.key, same(key));
        expect(page.child, same(child));
        expect(page.arguments, same(extra));
      });
    });
  });
}
