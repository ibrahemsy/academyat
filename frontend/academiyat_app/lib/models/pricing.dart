/// Pricing helpers for course checkout.
/// These rules must stay consistent with the .NET CourseCheckoutPricingPolicy.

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

String formatMinorAmount(int amountMinor, String currencyCode) {
  final major = amountMinor / 100.0;
  return '${major.toStringAsFixed(2)} $currencyCode';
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
