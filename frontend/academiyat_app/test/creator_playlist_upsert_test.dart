import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('creator playlist upsert', () {
    test('adds the newly created playlist without dropping existing entries', () {
      final result = upsertCreatorPlaylist(
        [
          {'id': 'existing', 'title': 'Existing'},
        ],
        {'id': 'new', 'title': 'New'},
      );

      expect(result, hasLength(2));
      expect(result.map((item) => item['id']), ['existing', 'new']);
    });

    test('replaces an existing entry instead of creating a duplicate', () {
      final result = upsertCreatorPlaylist(
        [
          {'id': 'same', 'title': 'Old'},
        ],
        {'id': 'same', 'title': 'Updated'},
      );

      expect(result, hasLength(1));
      expect(result.single['title'], 'Updated');
    });

    test('does not append a response without an identifier', () {
      final result = upsertCreatorPlaylist(
        [
          {'id': 'existing', 'title': 'Existing'},
        ],
        {'title': 'Unidentified'},
      );

      expect(result, hasLength(1));
      expect(result.single['id'], 'existing');
    });
  });
}
