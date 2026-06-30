import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/contact/ui/contact_list_page.dart';

void main() {
  test('ContactListPage 应可导入', () {
    expect(const ContactListPage(), isA<ContactListPage>());
  });
}
