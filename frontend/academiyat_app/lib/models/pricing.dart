/// Pricing helpers for course checkout.
/// These rules must stay consistent with the .NET CourseCheckoutPricingPolicy.
import 'package:intl/intl.dart';

const int maximumSafeMinorUnitAmount = 9007199254740991;

bool isExplicitlyFreeCoursePricing(Map<String, dynamic> course) {
  final pricing = course['pricing'];
  return pricing is Map &&
      pricing['isFree'] == true &&
      pricing['amountMinor'] == 0 &&
      (pricing['discountMinor'] == null || pricing['discountMinor'] == 0);
}

bool hasValidPaidCoursePricing(Map<String, dynamic> course) {
  final pricing = course['pricing'];
  if (pricing is! Map || pricing['isFree'] != false) return false;
  final amount = pricing['amountMinor'];
  final discount = pricing['discountMinor'] ?? 0;
  final currency = pricing['currencyCode']?.toString() ?? '';
  return amount is int &&
      amount > 0 &&
      amount <= maximumSafeMinorUnitAmount &&
      discount is int &&
      discount >= 0 &&
      discount < amount &&
      RegExp(r'^[A-Z]{3}$').hasMatch(currency);
}

bool canPurchaseCourse(Map<String, dynamic> course) {
  return isExplicitlyFreeCoursePricing(course) ||
      hasValidPaidCoursePricing(course);
}

int _currencyMinorUnitDigits(String currencyCode) {
  if (!RegExp(r'^[A-Z]{3}

int? netPayableMinor(Map<String, dynamic> course) {
  final pricing = course['pricing'];
  if (pricing is! Map) return null;
  if (pricing['isFree'] == true) return 0;
  final amount = pricing['amountMinor'];
  final discount = pricing['discountMinor'] ?? 0;
  if (amount is! int || discount is! int) return null;
  return amount - discount;
}
).hasMatch(currencyCode)) return 2;
  try {
    final digits = NumberFormat.currency(
      locale: 'en_US',
      name: currencyCode,
    ).decimalDigits;
    return digits != null && digits >= 0 && digits <= 4 ? digits : 2;
  } on ArgumentError {
    return 2;
  }
}

/// Formats integer minor units with the currency's ISO 4217 decimal scale.
/// BigInt arithmetic avoids floating-point rounding for large wallet balances.
String formatMinorAmount(int amountMinor, String currencyCode) {
  final code = currencyCode.trim().toUpperCase();
  final digits = _currencyMinorUnitDigits(code);
  final divisor = BigInt.from(10).pow(digits);
  final absolute = BigInt.from(amountMinor).abs();
  final whole = absolute ~/ divisor;
  final fraction = absolute.remainder(divisor);
  final sign = amountMinor < 0 ? '-' : '';
  final formatted = digits == 0
      ? '$sign$whole'
      : '$sign$whole.${fraction.toString().padLeft(digits, '0')}';
  return '$formatted ${code}'.trim();
}

int? netPayableMinor(Map<String, dynamic> course) {
  final pricing = course['pricing'];
  if (pricing is! Map) return null;
  if (pricing['isFree'] == true) return 0;
  final amount = pricing['amountMinor'];
  final discount = pricing['discountMinor'] ?? 0;
  if (amount is! int || discount is! int) return null;
  return amount - discount;
}
