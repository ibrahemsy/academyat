/// Production Flutter entrypoint for Academiyat.
/// The structured application is composed from the role-specific screens in
/// lib/screens. The previous monolithic entrypoint contained duplicate class
/// and main() declarations; it is intentionally no longer compiled here.
import 'main_v2.dart' as structured;

void main() => structured.main();

double lessonPlaybackPercent(
  Duration position,
  Duration duration, {
  bool completed = false,
}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  final ratio = position.inMicroseconds / duration.inMicroseconds;
  return (ratio * 100).clamp(0.0, 99.9).toDouble();
}
