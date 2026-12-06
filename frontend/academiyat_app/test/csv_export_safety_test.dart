import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  test('quotes ordinary values and escapes embedded quotes', () {
    expect(safeCsvCell('Academiyat "Global"'), '"Academiyat ""Global"""');
    expect(safeCsvCell(1250), '"1250"');
  });

  test('neutralizes spreadsheet formula prefixes', () {
    expect(safeCsvCell('=HYPERLINK("https://evil.invalid")'),
        '"\'=HYPERLINK(""https://evil.invalid"")"');
    expect(safeCsvCell('  +SUM(A1:A2)'), '"\'  +SUM(A1:A2)"');
    expect(safeCsvCell('@SUM(A1:A2)'), '"\'@SUM(A1:A2)"');
    expect(safeCsvCell('-1+2'), '"\'-1+2"');
    expect(safeCsvCell('\t=1+1'), '"\'\t=1+1"');
    expect(safeCsvCell('\r=1+1'), '"\'\r=1+1"');
  });

  test('does not alter safe negative-looking text after a letter', () {
    expect(safeCsvCell('course-101'), '"course-101"');
  });
}
