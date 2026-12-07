import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('isSafePaymentCheckoutUrl', () {
    test('accepts valid HTTPS provider checkout URLs', () {
      expect(
        isSafePaymentCheckoutUrl('https://payments.example/checkout/session-1'),
        isTrue,
      );
    });

    test('trims surrounding whitespace before validating', () {
      expect(
        isSafePaymentCheckoutUrl('  https://payments.example/checkout  '),
        isTrue,
      );
    });

    test('rejects non-HTTPS and executable schemes', () {
      expect(isSafePaymentCheckoutUrl('http://payments.example/checkout'), isFalse);
      expect(isSafePaymentCheckoutUrl('javascript:alert(1)'), isFalse);
      expect(isSafePaymentCheckoutUrl('file:///etc/passwd'), isFalse);
    });

    test('rejects relative URLs and URLs without a host', () {
      expect(isSafePaymentCheckoutUrl('/checkout/session-1'), isFalse);
      expect(isSafePaymentCheckoutUrl('https:///checkout'), isFalse);
    });

    test('rejects embedded credentials and oversized values', () {
      expect(
        isSafePaymentCheckoutUrl('https://user:secret@payments.example/checkout'),
        isFalse,
      );
      expect(
        isSafePaymentCheckoutUrl('https://payments.example/${List.filled(2048, 'a').join()}'),
        isFalse,
      );
    });

    test('rejects empty and null values', () {
      expect(isSafePaymentCheckoutUrl(null), isFalse);
      expect(isSafePaymentCheckoutUrl('  '), isFalse);
    });
  });
}
