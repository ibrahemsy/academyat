import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  test('default API origin matches the local Compose API port', () {
    expect(apiBaseUrl, 'http://localhost:8080');
  });
}
