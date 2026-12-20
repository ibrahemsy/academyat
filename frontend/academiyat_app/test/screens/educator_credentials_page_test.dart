import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:academiyat_app/screens/instructor/educator_credentials_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget page({
    required Future<Map<String, dynamic>?> Function() profile,
    Future<List<Map<String, dynamic>>> Function()? credentials,
    Future<List<Map<String, dynamic>>> Function()? categories,
    Future<void> Function(String credentialId)? submitCredential,
  }) => MaterialApp(
        home: EducatorCredentialsPage(
          loadProfile: profile,
          loadCredentials: credentials ?? () async => [],
          loadCategories: categories ?? () async => [
            {'code': 'school_teacher', 'displayName': {'ar': 'مدرس مدرسي'}},
            {'code': 'professional_trainer', 'displayName': {'ar': 'مدرب مهني'}},
          ],
          submitCredential: submitCredential,
        ),
      );

  testWidgets('loads educator profile and credential records on entry', (tester) async {
    await tester.pumpWidget(page(
      profile: () async => {
        'displayName': 'مدرس تجريبي',
        'biography': 'خبرة في البرمجة',
        'countryCode': 'GB',
        'timeZone': 'Europe/London',
        'experienceYears': 8,
        'publicProfile': true,
        'languages': ['ar', 'en'],
        'teachingModes': ['online'],
        'categories': ['school_teacher'],
      },
      credentials: () async => [
        {
          'id': 'credential-1',
          'title': 'بكالوريوس هندسة',
          'issuingOrganization': 'جامعة دمشق',
          'verificationStatus': 'pending_review',
        },
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('بيانات ملف المدرّس'), findsOneWidget);
    expect(find.text('لغات التدريس'), findsOneWidget);
    expect(find.text('أنماط التدريس'), findsOneWidget);
    expect(find.text('مجالات الاختصاص'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
        widget is TextField && widget.controller?.text == 'GB'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
        widget is TextField && widget.controller?.text == 'Europe/London'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
        widget is TextField && widget.controller?.text == '8'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    await tester.scrollUntilVisible(
      find.text('حفظ الملف وإرساله للمراجعة'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('حفظ الملف وإرساله للمراجعة'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('إضافة اعتماد مهني'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('إضافة اعتماد مهني'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('بكالوريوس هندسة'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('اعتماداتي المسجلة'), findsOneWidget);
    expect(find.text('بكالوريوس هندسة'), findsOneWidget);
    expect(find.textContaining('قيد المراجعة'), findsOneWidget);
    expect(find.text('إعادة التحقق'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing educator profile displays the creation form', (tester) async {
    await tester.pumpWidget(page(profile: () async => null));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'إنشاء ملف المدرّس'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('إنشاء ملف المدرّس'), findsNWidgets(2));
    expect(find.text('الاسم المهني'), findsOneWidget);
    expect(find.text('إعادة التحقق'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile server failure offers retry instead of a false create form', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(page(profile: () async {
      attempts++;
      if (attempts == 1) throw Exception('تعذر التحقق من ملف المدرّس (HTTP 503).');
      return null;
    }));
    await tester.pumpAndSettle();

    expect(find.text('تعذر التحقق من ملف المدرّس (HTTP 503).'), findsOneWidget);
    expect(find.text('إعادة التحقق'), findsOneWidget);
    expect(find.text('إنشاء ملف المدرّس'), findsNothing);

    await tester.tap(find.text('إعادة التحقق'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'إنشاء ملف المدرّس'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('إنشاء ملف المدرّس'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('credential-list errors keep profile available and allow refresh', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(page(
      profile: () async => {'displayName': 'مدرس تجريبي'},
      credentials: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل الاعتمادات (HTTP 503).');
        return [];
      },
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('إضافة اعتماد مهني'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('إضافة اعتماد مهني'), findsOneWidget);
    expect(find.text('تعذر تحميل الاعتمادات (HTTP 503).'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث القائمة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('لا توجد اعتمادات مسجلة حتى الآن.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('prevents duplicate submissions for the same credential', (tester) async {
    final pending = Completer<void>();
    var submissions = 0;
    await tester.pumpWidget(page(
      profile: () async => {'displayName': 'مدرس تجريبي'},
      credentials: () async => [
        {
          'id': 'credential-1',
          'title': 'بكالوريوس هندسة',
          'issuingOrganization': 'جامعة دمشق',
          'verificationStatus': 'unsubmitted',
        },
      ],
      submitCredential: (id) {
        expect(id, 'credential-1');
        submissions++;
        return pending.future;
      },
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('إرسال للمراجعة'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('إرسال للمراجعة'));
    await tester.pump();
    expect(submissions, 1);

    await tester.tap(find.text('إرسال للمراجعة'));
    await tester.pump();
    expect(submissions, 1);

    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('تم إرسال الاعتماد للمراجعة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ignores a credential file picker result after leaving the page',
      (tester) async {
    final pending = Completer<FilePickerResult?>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => EducatorCredentialsPage(
                  loadProfile: () async => {'displayName': 'مدرس تجريبي'},
                  loadCredentials: () async => [],
                  loadCategories: () async => [],
                  pickCredentialFile: () => pending.future,
                ),
              ),
            ),
            child: const Text('فتح الملف المهني'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('فتح الملف المهني'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('اختيار مستند PDF ورفعه'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('اختيار مستند PDF ورفعه'));
    await tester.pump();

    await tester.pageBack();
    await tester.pump();

    pending.complete(FilePickerResult([
      PlatformFile(
        name: 'proof.pdf',
        size: 1,
        bytes: Uint8List.fromList([1]),
      ),
    ]));
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('مدرس تجريبي'), findsNothing);
  });
}
