import 'package:flutter_test/flutter_test.dart';

bool isCurrentCreatorPlaylistResponse(
  String? selectedPlaylistId,
  String responsePlaylistId,
) => selectedPlaylistId == responsePlaylistId;

void main() {
  group('creator playlist response selection', () {
    test('accepts items only for the currently selected playlist', () {
      expect(isCurrentCreatorPlaylistResponse('playlist-a', 'playlist-a'), isTrue);
    });

    test('ignores a late response from a previously selected playlist', () {
      expect(isCurrentCreatorPlaylistResponse('playlist-b', 'playlist-a'), isFalse);
    });

    test('ignores responses after the selection has been cleared', () {
      expect(isCurrentCreatorPlaylistResponse(null, 'playlist-a'), isFalse);
    });
  });
}
