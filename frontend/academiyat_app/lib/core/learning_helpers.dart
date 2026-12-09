Uri buildCertificatePageUri({
  required String apiUrl,
  required String certificateNumber,
  String? pageUrl,
}) {
  final normalizedApi = apiUrl.replaceFirst(RegExp(r'/+$'), '');
  final configuredPage = (pageUrl ?? '').trim();
  final page = configuredPage.isEmpty
      ? '$normalizedApi/certificate.html'
      : configuredPage;
  return Uri.parse(page).replace(queryParameters: {
    'api': normalizedApi,
    'code': certificateNumber,
  });
}

double lessonPlaybackPercent(Duration position, Duration duration, {bool completed = false}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  return (position.inMilliseconds * 100 / duration.inMilliseconds)
      .clamp(0.0, 99.9).toDouble();
}

double calculateWeightedLearningProgress(
  Iterable<Map<String, dynamic>> enrollments,
) {
  var totalLessons = 0;
  var weightedProgress = 0.0;
  for (final enrollment in enrollments) {
    final tracked = (enrollment['trackedLessons'] as num?)?.toInt() ?? 0;
    if (tracked <= 0) continue;
    final progress = ((enrollment['averageProgressPercent'] as num?)?.toDouble() ?? 0)
        .clamp(0.0, 100.0).toDouble();
    totalLessons += tracked;
    weightedProgress += tracked * progress;
  }
  return totalLessons == 0 ? 0 : weightedProgress / totalLessons;
}

/// Formats an integer amount stored in ISO-4217 minor units.
/// Currencies not listed here use the standard two-decimal exponent.
String formatMinorCurrency(num amountMinor, String currencyCode) {
  final code = currencyCode.trim().toUpperCase();
  const zeroDecimal = {'BIF', 'CLP', 'DJF', 'GNF', 'ISK', 'JPY', 'KMF', 'KRW', 'PYG', 'RWF', 'UGX', 'UYI', 'VND', 'VUV', 'XAF', 'XOF', 'XPF'};
  const threeDecimal = {'BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND'};
  const fourDecimal = {'CLF', 'UYW'};
  final exponent = zeroDecimal.contains(code)
      ? 0
      : threeDecimal.contains(code)
          ? 3
          : fourDecimal.contains(code)
              ? 4
              : 2;
  final value = amountMinor.round();
  final negative = value < 0;
  final digits = value.abs().toString().padLeft(exponent + 1, '0');
  final split = digits.length - exponent;
  final whole = exponent == 0 ? digits : digits.substring(0, split);
  final grouped = whole.replaceAllMapped(
    RegExp(r'(\\d)(?=(\\d{3})+(?!\\d))'),
    (match) => '${match[1]},',
  );
  final fraction = exponent == 0 ? '' : '.${digits.substring(split)}';
  return '${negative ? '-' : ''}$grouped$fraction $code';
}
