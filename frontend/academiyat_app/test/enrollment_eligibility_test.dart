import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('canRequestEnrollmentCertificate', () {
    test('allows a completed enrollment', () {
      expect(
        canRequestEnrollmentCertificate({'status': 'completed'}),
        isTrue,
      );
    });

    test('does not allow an active enrollment', () {
      expect(
        canRequestEnrollmentCertificate({'status': 'active'}),
        isFalse,
      );
    });

    test('does not allow pending, cancelled, or unknown states', () {
      for (final status in ['pending', 'cancelled', 'expired', 'unknown']) {
        expect(
          canRequestEnrollmentCertificate({'status': status}),
          isFalse,
          reason: 'status=$status must not qualify for a completion certificate',
        );
      }
    });

    test('fails closed when status is missing or malformed', () {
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
