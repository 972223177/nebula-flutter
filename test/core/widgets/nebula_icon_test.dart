import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

void main() {
  testWidgets('NebulaIcon 默认回落 IconTheme 的 size / color', (tester) async {
    const double iconSize = 20.0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          iconTheme: const IconThemeData(size: iconSize, color: Colors.red),
        ),
        home: const Scaffold(
          body: NebulaIcon(Icons.add, semanticLabel: 'add'),
        ),
      ),
    );
    final Icon icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.size, iconSize);
    expect(icon.color, Colors.red);
    expect(icon.semanticLabel, 'add');
  });

  testWidgets('NebulaIcon 显式 size / color 覆盖 IconTheme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          iconTheme: const IconThemeData(size: 20, color: Colors.red),
        ),
        home: const Scaffold(
          body: NebulaIcon(Icons.add, size: 32, color: Colors.blue),
        ),
      ),
    );
    final Icon icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.size, 32);
    expect(icon.color, Colors.blue);
  });
}
