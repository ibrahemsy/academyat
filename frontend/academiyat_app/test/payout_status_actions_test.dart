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
  group('localizedPayoutStatusLabel', () {
    test('translates all payout lifecycle states', () {
      expect(localizedPayoutStatusLabel('requested'), 'بانتظار المراجعة');
      expect(localizedPayoutStatusLabel('under_review'), 'قيد المراجعة');
      expect(localizedPayoutStatusLabel('approved'), 'تمت الموافقة');
      expect(localizedPayoutStatusLabel('processing'), 'قيد تنفيذ التحويل');
      expect(localizedPayoutStatusLabel('paid'), 'مدفوع');
      expect(localizedPayoutStatusLabel('rejected'), 'مرفوض');
      expect(localizedPayoutStatusLabel('failed'), 'تعذّر التحويل');
      expect(localizedPayoutStatusLabel('cancelled'), 'ملغى');
    });

    test('handles normalized and unknown states safely', () {
      expect(localizedPayoutStatusLabel(' Approved '), 'تمت الموافقة');
      expect(localizedPayoutStatusLabel(null), 'حالة غير معروفة');
      expect(localizedPayoutStatusLabel('unexpected'), 'حالة غير معروفة');
    });
  });

}
