import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('creator analytics privacy formatting', () {
    test('hides average score until the privacy threshold is met', () {
      expect(formatCreatorAnalyticsPercent(null), 'يظهر بعد 5 طلاب');
      expect(formatCreatorAnalyticsPercent(72), '72.0%');
      expect(formatCreatorAnalyticsPercent(72.456), '72.5%');
    });

    test('hides pass totals when the cohort is too small', () {
      expect(formatCreatorAnalyticsCount(null), 'يظهر بعد 5 طلاب');
      expect(formatCreatorAnalyticsCount(12), '12');
      expect(formatCreatorAnalyticsCount(0), '0');
    });
  });
}
