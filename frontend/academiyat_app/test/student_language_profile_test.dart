import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/student_language_profile.dart';
import 'package:academiyat_app/visual_vocabulary_repository.dart';

void main() {
  test('Arabic-to-Turkish profile exposes only Arabic Turkish English', () {
    final profile = StudentLanguageProfile.arabicToTurkish;
    expect(profile.visibleLanguages, ['ar', 'tr', 'en']);
    expect(profile.showBridgeLanguage, isTrue);
    final result = profile.visibleTranslations({
      'ar':'تفاحة','tr':'elma','en':'apple','de':'Apfel'});
    expect(result.keys, ['ar','tr','en']);
    expect(result.containsKey('de'), isFalse);
  });

  test('bridge language can be hidden', () {
    const profile = StudentLanguageProfile(nativeLanguage:'ar',
      targetLanguage:'tr', bridgeLanguage:'en', showBridgeLanguage:false);
    expect(profile.visibleLanguages, ['ar','tr']);
  });

  test('duplicate language settings are rejected', () {
    expect(() => StudentLanguageProfile.fromJson({
      'nativeLanguage':'ar','targetLanguage':'ar','bridgeLanguage':'en'}),
      throwsFormatException);
  });

  test('category omits words missing one of the learner languages', () {
    final category = VisualVocabularyCategory.fromJson({
      'meta':{'category':'sample','image_format':'webp'},
      'category_name':{'ar':'تجريبي'},
      'items':[
        {'code':'abc123','file':'images/abc123.webp','status':'pending',
          'meanings':{'ar':'تفاحة','tr':'elma','en':'apple','de':'Apfel'}},
        {'code':'def456','file':'images/def456.webp','status':'pending',
          'meanings':{'ar':'موز','tr':'muz'}}
      ]});
    expect(category.forProfile(StudentLanguageProfile.arabicToTurkish), hasLength(1));
    expect(category.forProfile(StudentLanguageProfile.arabicToTurkish).single.code,'abc123');
  });
}
