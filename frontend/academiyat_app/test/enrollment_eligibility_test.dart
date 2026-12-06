import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('canRequestEnrollmentCertificate', () {
    test('allows active and completed enrollments to request server validation', () {
      expect(canRequestEnrollmentCertificate({'status': 'active'}), isTrue);
      expect(canRequestEnrollmentCertificate({'status': 'completed'}), isTrue);
    });

    test('rejects pending, cancelled, expired, and unknown states', () {
      for (final status in ['pending', 'cancelled', 'expired', 'unknown']) {
        expect(
          canRequestEnrollmentCertificate({'status': status}),
          isFalse,
          reason: 'status=$status must not qualify for certificate issuance',
        );
      }
    });

    test('fails closed when status is missing or null', () {
      expect(canRequestEnrollmentCertificate({}), isFalse);
      expect(canRequestEnrollmentCertificate({'status': null}), isFalse);
    });
  });

  group('canContinueEnrollment', () {
    test('allows active and completed enrollments only', () {
      expect(canContinueEnrollment({'status': 'active'}), isTrue);
      expect(canContinueEnrollment({'status': 'completed'}), isTrue);
      expect(canContinueEnrollment({'status': 'pending'}), isFalse);
      expect(canContinueEnrollment({'status': 'cancelled'}), isFalse);
    });
  });
}
