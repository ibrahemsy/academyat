import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  const duration = Duration(minutes: 10);

  test('calculates playback percentage from the current position', () {
    expect(lessonPlaybackPercent(const Duration(minutes: 2), duration), 20);
  });

  test('does not mark a nearly finished video completed automatically', () {
    expect(
      lessonPlaybackPercent(const Duration(minutes: 10), duration),
      99.9,
    );
  });

  test('marks completed only when the player reports completion', () {
    expect(
      lessonPlaybackPercent(duration, duration, completed: true),
      100,
    );
  });

  test('handles unknown duration safely', () {
    expect(lessonPlaybackPercent(const Duration(seconds: 4), Duration.zero), 0);
  });

  test('clamps invalid positions to the supported range', () {
    expect(lessonPlaybackPercent(Duration.zero, duration), 0);
    expect(
      lessonPlaybackPercent(const Duration(minutes: 12), duration),
      99.9,
    );
  });
}
