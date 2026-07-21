import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_motion.dart';

void main() {
  group('AppMotion.defaultSpring', () {
    test('is a SpringDescription with correct parameters', () {
      expect(AppMotion.defaultSpring, isA<SpringDescription>());
      expect(AppMotion.defaultSpring.mass, 1.0);
      expect(AppMotion.defaultSpring.stiffness, 400.0);
      expect(AppMotion.defaultSpring.damping, 28.0);
    });

    test('does not rename or delete existing spring curve', () {
      // Verify existing API is untouched
      expect(AppMotion.spring, isA<Curve>());
      expect(AppMotion.spring, Curves.elasticOut);
    });
  });

  group('AppMotion durations', () {
    test('fast is 150ms', () {
      expect(AppMotion.fast, const Duration(milliseconds: 150));
    });
  });
}
