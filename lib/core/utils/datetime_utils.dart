import 'dart:ui';

int cosMs(VoidCallback block) {
  final tsStart = DateTime.now().millisecondsSinceEpoch;
  block();
  final tsEnd = DateTime.now().millisecondsSinceEpoch;
  return tsEnd - tsStart;
}
