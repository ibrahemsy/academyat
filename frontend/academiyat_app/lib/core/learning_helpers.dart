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
