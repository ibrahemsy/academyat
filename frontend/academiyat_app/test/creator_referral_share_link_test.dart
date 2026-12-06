import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('buildCreatorReferralShareUri', () {
    const code = '0123456789abcdef0123456789abcdef';

    test('preserves existing query values and adds referral code', () {
      final result = buildCreatorReferralShareUri(
        baseUri: Uri.parse('https://academy.example/?lang=ar&campaign=spring#old'),
        code: code,
      );

      expect(result, isNotNull);
      expect(result!.scheme, 'https');
      expect(result.queryParameters['lang'], 'ar');
      expect(result.queryParameters['campaign'], 'spring');
      expect(result.queryParameters['ref'], code);
      expect(result.fragment, isEmpty);
    });

    test('normalizes referral code to lowercase', () {
      final result = buildCreatorReferralShareUri(
        baseUri: Uri.parse('https://academy.example/'),
        code: code.toUpperCase(),
      );

      expect(result!.queryParameters['ref'], code);
    });

    test('rejects malformed referral codes', () {
      expect(
        buildCreatorReferralShareUri(
          baseUri: Uri.parse('https://academy.example/'),
          code: 'not-a-code',
        ),
        isNull,
      );
    });

    test('does not create public links for non-web URI schemes', () {
      expect(
        buildCreatorReferralShareUri(
          baseUri: Uri.parse('file:///app/academiyat'),
          code: code,
        ),
        isNull,
      );
    });
  });
}
