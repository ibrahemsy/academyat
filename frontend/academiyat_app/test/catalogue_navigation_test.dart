import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('filterAcademiesByStage', () {
    final academies = [
      Academy(id: 'basic-one', title: {'ar': 'الأساسية'}, stage: 'basic'),
      Academy(id: 'secondary-one', title: {'ar': 'الثانوية'}, stage: 'secondary'),
      Academy(id: 'university-one', title: {'ar': 'الجامعية'}, stage: 'university'),
      Academy(id: 'professional-one', title: {'ar': 'المهنية'}, stage: 'professional'),
    ];

    test('returns every academy when no stage is selected', () {
      expect(filterAcademiesByStage(academies), hasLength(4));
      expect(filterAcademiesByStage(academies, stage: ''), hasLength(4));
    });

    test('returns only academies belonging to the selected stage', () {
      final result = filterAcademiesByStage(academies, stage: 'secondary');
      expect(result.map((academy) => academy.id), ['secondary-one']);
    });

    test('returns an empty list for a stage with no academies', () {
      expect(filterAcademiesByStage(academies, stage: 'unknown'), isEmpty);
    });

    test('preserves the original order of matching academies', () {
      final source = [
        academies[1],
        academies[0],
        academies[3],
      ];
      expect(
        filterAcademiesByStage(source, stage: 'basic').map((item) => item.id),
        ['basic-one'],
      );
      expect(
        filterAcademiesByStage(source).map((item) => item.id),
        ['secondary-one', 'basic-one', 'professional-one'],
      );
    });
  });
}
