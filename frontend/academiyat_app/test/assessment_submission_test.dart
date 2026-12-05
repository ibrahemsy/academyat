import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('missingAssessmentQuestionIds', () {
    final questions = <Map<String, dynamic>>[
      {'id': 'choice-1', 'type': 'single_choice'},
      {'id': 'multi-1', 'type': 'multiple_choice'},
      {'id': 'short-1', 'type': 'short_answer'},
    ];

    test('requires a selected option or non-empty text answer', () {
      expect(missingAssessmentQuestionIds(questions, {
        'choice-1': {'a'}, 'multi-1': {'b', 'c'}, 'short-1': {'Paris'},
      }), isEmpty);
    });

    test('treats whitespace-only short answers as unanswered', () {
      expect(missingAssessmentQuestionIds(questions, {
        'choice-1': {'a'}, 'multi-1': {'b'}, 'short-1': {'  \n  '},
      }), ['short-1']);
    });

    test('returns all unanswered question identifiers in order', () {
      expect(missingAssessmentQuestionIds(questions, const {}),
          ['choice-1', 'multi-1', 'short-1']);
    });

    test('ignores questions without identifiers safely', () {
      expect(missingAssessmentQuestionIds([
        {'type': 'short_answer'}, {'id': 'q1', 'type': 'short_answer'},
      ], const {}), ['q1']);
    });
  });
}
