import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('creator YouTube playlist URL validation', () {
    test('accepts supported HTTPS playlist links', () {
      expect(
        isValidCreatorYouTubePlaylistUrl(
          'https://www.youtube.com/playlist?list=PL_abc-123',
        ),
        isTrue,
      );
      expect(
        isValidCreatorYouTubePlaylistUrl(
          'https://m.youtube.com/playlist?list=PL123',
        ),
        isTrue,
      );
    });

    test('rejects unsafe, malformed, and ambiguous playlist links', () {
      for (final value in [
        'http://www.youtube.com/playlist?list=PL123',
        'https://youtube.com.evil.example/playlist?list=PL123',
        'https://youtube.com@evil.example/playlist?list=PL123',
        'https://youtube.com/playlist?list=PL123&list=PL456',
        'https://youtube.com/playlist?list=',
        'https://youtube.com/playlist?list=${'a' * 129}',
        'https://youtube.com/watch?v=abcdefghijk',
        'https://youtube.com/playlist?list=PL123#fragment',
      ]) {
        expect(isValidCreatorYouTubePlaylistUrl(value), isFalse, reason: value);
      }
    });

    test('rejects non-standard ports, trailing-dot hosts, and encoded paths', () {
      for (final value in [
        'https://youtube.com:444/playlist?list=PL123',
        'https://youtube.com./playlist?list=PL123',
        'https://youtube.com/%70laylist?list=PL123',
        'https://youtube.com/playlist/?list=PL123',
        'https://youtube.com/playlist?list=PL123&redirect=https://evil.example',
      ]) {
        expect(isValidCreatorYouTubePlaylistUrl(value), isFalse, reason: value);
      }
    });
  });

  group('creator YouTube video URL validation', () {
    test('accepts watch, short, embed, and shorts links', () {
      for (final value in [
        'https://www.youtube.com/watch?v=abcdefghijk',
        'https://youtu.be/abcdefghijk',
        'https://youtube.com/embed/abcdefghijk',
        'https://m.youtube.com/shorts/abcdefghijk',
      ]) {
        expect(isValidCreatorYouTubeVideoUrl(value), isTrue, reason: value);
      }
    });

    test('rejects unsafe and ambiguous video links', () {
      for (final value in [
        'http://youtube.com/watch?v=abcdefghijk',
        'https://youtube.com.evil.example/watch?v=abcdefghijk',
        'https://youtube.com@evil.example/watch?v=abcdefghijk',
        'https://youtube.com/watch?v=abcdefghijk&v=12345678901',
        'https://youtube.com/watch?v=too-short',
        'https://youtu.be/abcdefghijk/extra',
        'https://youtube.com/embed/abcdefghijk#fragment',
      ]) {
        expect(isValidCreatorYouTubeVideoUrl(value), isFalse, reason: value);
      }
    });

    test('rejects non-standard ports, trailing-dot hosts, and extra path segments', () {
      for (final value in [
        'https://youtube.com:444/watch?v=abcdefghijk',
        'https://youtube.com./watch?v=abcdefghijk',
        'https://youtube.com/embed/abcdefghijk/extra',
        'https://youtube.com/shorts/abcdefghijk/extra',
        'https://youtu.be/abcdefghijk/',
      ]) {
        expect(isValidCreatorYouTubeVideoUrl(value), isFalse, reason: value);
      }
    });
  });
}
