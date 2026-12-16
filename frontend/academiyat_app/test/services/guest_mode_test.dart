import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/services/guest_mode.dart';

void main() {
  setUp(GuestMode.leave);

  test('visitor mode is disabled until explicitly entered', () {
    expect(GuestMode.isEnabled, isFalse);
  });

  test('enter enables visitor mode and leave disables it', () {
    GuestMode.enter();
    expect(GuestMode.isEnabled, isTrue);

    GuestMode.leave();
    expect(GuestMode.isEnabled, isFalse);
  });
}
