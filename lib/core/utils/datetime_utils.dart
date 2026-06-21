import 'dart:ui';

int costMs(VoidCallback block) {
  final tsStart = DateTime.now().millisecondsSinceEpoch;
  block();
  final tsEnd = DateTime.now().millisecondsSinceEpoch;
  return tsEnd - tsStart;
}
