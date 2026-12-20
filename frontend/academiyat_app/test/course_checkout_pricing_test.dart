import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';
import 'package:academiyat_app/models/pricing.dart' as pricing_models;

void main() {
  group('course checkout pricing policy', () {
    test('formats minor units using the currency decimal scale', () {
      expect(pricing_models.formatMinorAmount(12345, 'USD'), '123.45 USD');
      expect(pricing_models.formatMinorAmount(12345, 'JPY'), '12345 JPY');
      expect(pricing_models.formatMinorAmount(12345, 'KWD'), '12.345 KWD');
      expect(pricing_models.formatMinorAmount(-12345, 'USD'), '-123.45 USD');
    });

    test('accepts only explicitly free zero-price courses', () {
      expect(
        isExplicitlyFreeCoursePricing({
          'pricing': {'isFree': true, 'amountMinor': 0, 'discountMinor': 0},
        }),
        isTrue,
      );
      expect(
        isExplicitlyFreeCoursePricing({
          'pricing': {'isFree': true, 'amountMinor': 0},
        }),
        isTrue,
      );
      expect(
        isExplicitlyFreeCoursePricing({
          'pricing': {'isFree': true, 'amountMinor': 0, 'discountMinor': 1},
        }),
        isFalse,
      );
      expect(
        isExplicitlyFreeCoursePricing({
          'pricing': {'isFree': false, 'amountMinor': 0},
        }),
        isFalse,
      );
    });

    test('accepts a valid paid price with an optional discount', () {
      expect(
        hasValidPaidCoursePricing({
          'pricing': {
            'isFree': false,
            'currencyCode': 'USD',
            'amountMinor': 12500,
            'discountMinor': 2500,
          },
        }),
        isTrue,
      );
      expect(
        hasValidPaidCoursePricing({
          'pricing': {
            'isFree': false,
            'currencyCode': 'EUR',
            'amountMinor': 4999,
          },
        }),
        isTrue,
      );
    });

    test('accepts the largest integer exactly representable on Flutter Web', () {
      expect(
        hasValidPaidCoursePricing({
          'pricing': {
            'isFree': false,
            'currencyCode': 'USD',
            'amountMinor': 9007199254740991,
          },
        }),
        isTrue,
      );
    });

    test('rejects missing, malformed, fractional and free paid prices', () {
      final invalidCourses = <Map<String, dynamic>>[
        {},
        {'pricing': null},
        {'pricing': {'isFree': true, 'currencyCode': 'USD', 'amountMinor': 0}},
        {'pricing': {'isFree': false, 'currencyCode': 'usd', 'amountMinor': 100}},
        {'pricing': {'isFree': false, 'currencyCode': 'US', 'amountMinor': 100}},
        {'pricing': {'isFree': false, 'currencyCode': 'USD', 'amountMinor': 0}},
        {'pricing': {'isFree': false, 'currencyCode': 'USD', 'amountMinor': 100.5}},
        {'pricing': {'isFree': false, 'currencyCode': 'USD', 'amountMinor': 9007199254740992}},
        {'pricing': {'isFree': false, 'currencyCode': 'USD', 'amountMinor': 100, 'discountMinor': 9007199254740992}},
        {'pricing': {'isFree': false, 'currencyCode': 'USD', 'amountMinor': 100, 'discountMinor': 100}},
        {'pricing': {'isFree': false, 'currencyCode': 'USD', 'amountMinor': 100, 'discountMinor': -1}},
      ];

      for (final course in invalidCourses) {
        expect(
          hasValidPaidCoursePricing(course),
          isFalse,
          reason: 'Expected invalid pricing to be rejected: $course',
        );
      }
    });
  });
}
