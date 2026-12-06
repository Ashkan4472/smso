import 'package:flutter_test/flutter_test.dart';
import 'package:smso/sms.dart';

void main() {
  test('phoneKey matches across formats', () {
    expect(phoneKey('+98 912 123 4567'), '9121234567');
    expect(phoneKey('09121234567'), '9121234567');
    expect(phoneKey('۰۹۱۲۱۲۳۴۵۶۷'), '9121234567');
    expect(phoneKey('Digikala'), '');
  });
}
