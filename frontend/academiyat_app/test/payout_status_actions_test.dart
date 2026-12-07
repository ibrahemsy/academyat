import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('allowedAdminPayoutActions', () {
    test('requested payout can enter review, approval, rejection or cancellation', () {
      expect(
        allowedAdminPayoutActions('requested'),
        ['under_review', 'approved', 'rejected', 'cancelled'],
      );
    });

    test('under-review payout retains only review-safe actions', () {
      expect(
        allowedAdminPayoutActions('under_review'),
        ['under_review', 'approved', 'rejected', 'cancelled'],
      );
    });

    test('approved payout can start processing, be rejected or cancelled', () {
      expect(
        allowedAdminPayoutActions('approved'),
        ['processing', 'rejected', 'cancelled'],
      );
    });

    test('processing payout can only be marked failed', () {
      expect(allowedAdminPayoutActions('processing'), ['failed']);
    });

    test('terminal and unknown statuses expose no actions', () {
      for (final status in [
        'failed',
        'rejected',
        'cancelled',
        'paid',
        'refunded',
        'unknown',
        '',
      ]) {
        expect(allowedAdminPayoutActions(status), isEmpty, reason: status);
      }
    });

    test('normalizes status case and whitespace', () {
      expect(allowedAdminPayoutActions(' Approved '), ['processing', 'rejected', 'cancelled']);
    });

    test('null status exposes no actions', () {
      expect(allowedAdminPayoutActions(null), isEmpty);
    });
  });
}
