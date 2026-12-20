import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../core/api_config.dart';
import '../models/pricing.dart';
import 'auth_service.dart';

class CheckoutService {
  CheckoutService({
    this.baseUrl,
    FlutterSecureStorage? storage,
    AuthService? auth,
    http.Client? client,
    Future<String?> Function(String key)? readStoredValue,
    Future<void> Function(String key, String value)? writeStoredValue,
    Future<void> Function(String key)? deleteStoredValue,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _auth = auth ?? AuthService(),
        _client = client,
        _readStoredValue = readStoredValue,
        _writeStoredValue = writeStoredValue,
        _deleteStoredValue = deleteStoredValue;

  final String? baseUrl;
  final FlutterSecureStorage _storage;
  final AuthService _auth;
  final http.Client? _client;
  final Future<String?> Function(String key)? _readStoredValue;
  final Future<void> Function(String key, String value)? _writeStoredValue;
  final Future<void> Function(String key)? _deleteStoredValue;
  final Map<String, Future<Map<String, dynamic>>> _manualPaymentInFlight = {};
  final Map<String, String> _manualPaymentSignatures = {};

  Future<String?> _read(String key) =>
      _readStoredValue?.call(key) ?? _storage.read(key: key);

  Future<void> _write(String key, String value) =>
      _writeStoredValue?.call(key, value) ?? _storage.write(key: key, value: value);

  Future<void> _delete(String key) =>
      _deleteStoredValue?.call(key) ?? _storage.delete(key: key);

  Future<http.Response> _post(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
  }) =>
      _client?.post(uri, headers: headers, body: body) ??
      http.post(uri, headers: headers, body: body);

  String get _base => baseUrl ?? apiBaseUrl;

  String _requestKey(String academyId, String courseId) =>
      'course-checkout-request:$academyId:$courseId';

  Future<String?> _token() => _auth.ensureAccessToken();

  Future<Map<String, dynamic>> requestManualPayment({
    required String academyId,
    required String courseId,
    required String method,
    required String evidence,
  }) {
    final normalizedAcademyId = academyId.trim();
    final normalizedCourseId = courseId.trim();
    final key = _requestKey(normalizedAcademyId, normalizedCourseId);
    final signature = jsonEncode([method.trim(), evidence.trim()]);
    final active = _manualPaymentInFlight[key];
    if (active != null) {
      if (_manualPaymentSignatures[key] != signature) {
        return Future<Map<String, dynamic>>.error(
          Exception('يوجد طلب دفع جارٍ لهذه الدورة ببيانات مختلفة. انتظر اكتماله قبل تغيير طريقة الدفع أو المرجع.'),
        );
      }
      return active;
    }

    late final Future<Map<String, dynamic>> operation;
    operation = _requestManualPayment(
      academyId: academyId,
      courseId: courseId,
      method: method,
      evidence: evidence,
    ).whenComplete(() {
      if (identical(_manualPaymentInFlight[key], operation)) {
        _manualPaymentInFlight.remove(key);
        _manualPaymentSignatures.remove(key);
      }
    });
    _manualPaymentSignatures[key] = signature;
    _manualPaymentInFlight[key] = operation;
    return operation;
  }

  Future<Map<String, dynamic>> _requestManualPayment({
    required String academyId,
    required String courseId,
    required String method,
    required String evidence,
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedCourseId = courseId.trim();
    final normalizedMethod = method.trim();
    final normalizedEvidence = evidence.trim();

    bool hasUnsafeIdentifier(String value) =>
        value.isEmpty ||
        value.length > 128 ||
        value.contains(RegExp(r'[\x00-\x1F\x7F]'));
    if (hasUnsafeIdentifier(normalizedAcademyId) ||
        hasUnsafeIdentifier(normalizedCourseId)) {
      throw ArgumentError('رمز الأكاديمية أو الدورة غير صالح.');
    }
    if (normalizedMethod != 'sham_cash' && normalizedMethod != 'in_person') {
      throw ArgumentError('طريقة الدفع المحددة غير مدعومة.');
    }
    if (normalizedEvidence.length > 500 ||
        normalizedEvidence.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        (normalizedMethod == 'sham_cash' && normalizedEvidence.isEmpty)) {
      throw ArgumentError('مرجع الدفع مطلوب لشام كاش ويجب ألا يتجاوز 500 محرف.');
    }

    final token = await _token();
    if (token == null) {
      throw Exception('سجّل الدخول أولاً لإرسال طلب الدفع.');
    }

    final storageKey = _requestKey(normalizedAcademyId, normalizedCourseId);
    final previousJson = await _read(storageKey);
    Map<String, dynamic>? previous;
    if (previousJson != null) {
      try {
        final decoded = jsonDecode(previousJson);
        if (decoded is Map) previous = Map<String, dynamic>.from(decoded);
      } catch (_) {
        // A corrupt local retry record is replaced with a fresh request key.
      }
    }

    final hasPending = previous?['idempotencyKey'] is String;
    final sameRequest = previous?['method'] == normalizedMethod &&
        previous?['evidence'] == normalizedEvidence;
    if (hasPending && !sameRequest) {
      throw Exception(
        'يوجد طلب إرسال سابق لم تُحسم نتيجته. أعد المحاولة بنفس طريقة الدفع ومرجع التحويل لتجنب إنشاء طلب مكرر.',
      );
    }

    final random = math.Random.secure();
    final idempotencyKey = hasPending
        ? previous!['idempotencyKey'].toString()
        : List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();

    await _write(
      storageKey,
      jsonEncode({
        'method': normalizedMethod,
        'evidence': normalizedEvidence,
        'idempotencyKey': idempotencyKey,
      }),
    );

    final response = await _post(
          Uri.parse('$_base/api/v1/learning/checkout/manual'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
            'Idempotency-Key': idempotencyKey,
          },
          body: jsonEncode({
            'academyId': normalizedAcademyId,
            'courseId': normalizedCourseId,
            'paymentMethod': normalizedMethod,
            'evidenceReference': normalizedEvidence,
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode == 401) {
      await _auth.clearToken();
    }

    dynamic body;
    try {
      body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FormatException(
        'تعذر قراءة استجابة طلب الدفع؛ احتفظنا بمفتاح إعادة المحاولة لتجنب تكرار الطلب.',
      );
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'checkout_order_pending' =>
          'لديك طلب دفع سابق لهذه الدورة ما زال قيد المراجعة. حدّث حالة الطلب بدلاً من إنشاء طلب جديد.',
        'invalid_checkout_request' => 'بيانات طلب الدفع غير مكتملة أو غير صالحة.',
        'course_not_purchasable' => 'هذه الدورة غير متاحة للشراء حالياً.',
        'already_enrolled' => 'أنت مسجل بالفعل في هذه الدورة.',
        'course_enrollment_exists' => 'أنت مسجل بالفعل في هذه الدورة.',
        'idempotency_key_conflict' =>
          'تعارض مفتاح طلب الدفع مع طلب سابق. لا تنشئ طلباً جديداً؛ تواصل مع الدعم مع الاحتفاظ برقم الطلب إن توفر.',
        'active_student_membership_required' =>
          'يجب أن يكون حسابك عضواً فعالاً في الأكاديمية قبل طلب الشراء.',
        'published_course_not_found' => 'الدورة غير منشورة أو لم تعد متاحة.',
        'idempotency_key_required' => 'تعذر تأكيد مفتاح الطلب الآمن؛ أعد المحاولة.',
        _ => response.statusCode == 503
            ? 'خدمة الدفع غير جاهزة حالياً. لم يتم تأكيد الطلب؛ يمكنك إعادة المحاولة.'
            : (body is Map
                    ? (body['message'] ?? body['title'] ?? body['detail'] ?? code)
                    : null)
                ?.toString() ??
                'تعذر إنشاء طلب الدفع (HTTP ${response.statusCode})',
      };
      throw Exception(message);
    }

    if (body is! Map) {
      throw const FormatException(
        'استجابة الخادم لا تحتوي بيانات طلب دفع صالحة؛ احتفظنا بمفتاح إعادة المحاولة لتجنب تكرار الطلب.',
      );
    }
    final orderId = body['orderId'];
    final normalizedOrderId = orderId is String ? orderId.trim() : '';
    final orderIdPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    final status = body['status'];
    if (!orderIdPattern.hasMatch(normalizedOrderId) ||
        status is! String ||
        !const {
          'pending_payment',
          'pending_manual_review',
          'paid',
        }.contains(status) ||
        body['paymentMethod'] != normalizedMethod) {
      throw const FormatException(
        'استجابة طلب الدفع ناقصة أو لا تطابق الطلب؛ احتفظنا بمفتاح إعادة المحاولة لتجنب إنشاء طلب مكرر.',
      );
    }

    // Keep the idempotency key until the server's success contract is verified.
    await _delete(storageKey);
    return Map<String, dynamic>.from(body);
  }

  Future<Map<String, dynamic>> requestWalletCheckout({
    required String academyId,
    required String courseId,
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedCourseId = courseId.trim();
    bool hasUnsafeIdentifier(String value) =>
        value.isEmpty ||
        value.length > 128 ||
        value.contains(RegExp(r'[\\x00-\\x1F\\x7F]'));
    if (hasUnsafeIdentifier(normalizedAcademyId) ||
        hasUnsafeIdentifier(normalizedCourseId)) {
      throw ArgumentError('رمز الأكاديمية أو الدورة غير صالح.');
    }

    final token = await _token();
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول أولاً للدفع من المحفظة.');
    }

    final storageKey =
        'course-wallet-checkout:$normalizedAcademyId:$normalizedCourseId';
    String? idempotencyKey;
    final previous = await _read(storageKey);
    if (previous != null) {
      try {
        final decoded = jsonDecode(previous);
        if (decoded is Map &&
            decoded['academyId'] == normalizedAcademyId &&
            decoded['courseId'] == normalizedCourseId &&
            decoded['idempotencyKey'] is String) {
          idempotencyKey = (decoded['idempotencyKey'] as String).trim();
        }
      } catch (_) {
        // Replace a corrupt retry record with a new idempotency key.
      }
    }
    idempotencyKey ??= List.generate(
      32,
      (_) => math.Random.secure().nextInt(16).toRadixString(16),
    ).join();

    await _write(
      storageKey,
      jsonEncode({
        'academyId': normalizedAcademyId,
        'courseId': normalizedCourseId,
        'idempotencyKey': idempotencyKey,
      }),
    );

    final response = await _post(
      Uri.parse('$_base/api/v1/learning/checkout/wallet'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
        'Idempotency-Key': idempotencyKey,
      },
      body: jsonEncode({
        'academyId': normalizedAcademyId,
        'courseId': normalizedCourseId,
      }),
    ).timeout(const Duration(seconds: 20));

    if (response.statusCode == 401) {
      await _auth.clearToken();
    }

    dynamic body;
    try {
      body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FormatException(
        'تعذر قراءة استجابة الدفع من المحفظة؛ احتفظنا بمفتاح المحاولة لتجنب الخصم المكرر.',
      );
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'insufficient_wallet_balance' =>
          'رصيد المحفظة غير كافٍ بهذه العملة. أضف رصيداً معتمداً ثم أعد المحاولة.',
        'active_student_membership_required' =>
          'يجب أن تكون عضواً فعالاً بصفة طالب في الأكاديمية.',
        'course_enrollment_exists' =>
          'أنت مسجل بالفعل في هذه الدورة.',
        'checkout_order_pending' =>
          'يوجد طلب دفع سابق لهذه الدورة قيد المراجعة. راجع طلباتك قبل إعادة الشراء.',
        'wallet_currency_not_allowed' =>
          'عملة هذه الدورة غير مفعلة في إعدادات مالية المنصة.',
        'idempotency_key_conflict' =>
          'تعارض مفتاح طلب الدفع مع طلب سابق. احتفظ برقم الطلب وتواصل مع الإدارة.',
        'published_course_not_found' =>
          'الدورة غير منشورة أو لم تعد متاحة.',
        'enrollment_state_conflict' =>
          'حالة تسجيلك السابقة لا تسمح بإتمام الدفع تلقائياً. تواصل مع إدارة الأكاديمية.',
        _ => response.statusCode == 503
            ? 'خدمة المحفظة غير جاهزة حالياً. لم يتم تأكيد الدفع.'
            : (body is Map
                    ? (body['message'] ?? body['title'] ?? body['detail'] ?? code)
                    : null)
                ?.toString() ??
                'تعذر الدفع من المحفظة (HTTP ${response.statusCode}).',
      };
      throw Exception(message);
    }

    if (body is! Map) {
      throw const FormatException(
        'استجابة الدفع لا تحتوي بيانات صالحة؛ احتفظنا بمفتاح المحاولة لتجنب تكرار الخصم.',
      );
    }

    final orderId = body['orderId']?.toString().trim() ?? '';
    final enrollmentId = body['enrollmentId']?.toString().trim() ?? '';
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}    required String academyId,
    required String courseId,
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedCourseId = courseId.trim();
    final hasUnsafeIdentifier = (String value) =>
        value.isEmpty ||
        value.length > 128 ||
        value.contains(RegExp(r'[\x00-\x1F\x7F]'));
    if (hasUnsafeIdentifier(normalizedAcademyId) ||
        hasUnsafeIdentifier(normalizedCourseId)) {
      throw ArgumentError('رمز الأكاديمية أو الدورة غير صالح.');
    }

    final token = await _token();
    if (token == null) {
      throw Exception('سجّل الدخول أولاً للتسجيل في الدورة.');
    }

    final response = await _post(
          Uri.parse('$_base/api/v1/learning/enrollments'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'academyId': normalizedAcademyId,
            'courseId': normalizedCourseId,
          }),
        )
        .timeout(const Duration(seconds: 15));

    dynamic body;
    try {
      body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FormatException('تعذر قراءة استجابة التسجيل من الخادم.');
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'course_checkout_required' =>
          'هذه دورة مدفوعة؛ يجب إكمال طلب الدفع وانتظار اعتماد الأكاديمية قبل فتح المحتوى.',
        'enrollment_state_conflict' =>
          'حالة تسجيلك السابقة لا تسمح بإعادة التسجيل تلقائياً. تواصل مع إدارة الأكاديمية.',
        'published_course_not_found' => 'الدورة غير منشورة أو لم تعد متاحة.',
        _ => response.statusCode == 402
            ? 'هذه الدورة تتطلب إتمام الدفع أولاً.'
            : response.statusCode == 403
                ? 'يجب أن تكون عضواً فعالاً بصفة طالب في الأكاديمية للتسجيل.'
                : response.statusCode == 503
                    ? 'خدمة التسجيل غير متاحة حالياً. حاول لاحقاً.'
                    : (body is Map
                            ? (body['message'] ??
                                body['title'] ??
                                body['detail'] ??
                                code)
                            : null)
                        ?.toString() ??
                        'تعذر التسجيل في الدورة (HTTP ${response.statusCode})',
      };
      throw Exception(message);
    }

    if (body is! Map) {
      throw const FormatException('استجابة التسجيل لا تحتوي بيانات صالحة.');
    }

    final enrollmentId = body['enrollmentId']?.toString().trim() ?? '';
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (!uuidPattern.hasMatch(enrollmentId) ||
        body['academyId']?.toString() != normalizedAcademyId ||
        body['courseId']?.toString() != normalizedCourseId ||
        body['status']?.toString() != 'active') {
      throw const FormatException(
        'استجابة التسجيل ناقصة أو لا تطابق الأكاديمية والدورة المطلوبة.',
      );
    }

    await _storage.write(
      key: 'enrollment:$normalizedAcademyId:$normalizedCourseId',
      value: enrollmentId,
    );
    return enrollmentId;
  }

  Future<Map<String, dynamic>> startEnrollmentOrCheckout({
    required String academyId,
    required String courseId,
    required Map<String, dynamic> course,
    required String method,
    required String evidence,
  }) async {
    if (isExplicitlyFreeCoursePricing(course)) {
      final enrollmentId = await enroll(
        academyId: academyId,
        courseId: courseId,
      );
      return {'type': 'enrollment', 'enrollmentId': enrollmentId};
    }
    if (!hasValidPaidCoursePricing(course)) {
      throw Exception('تسعير هذه الدورة غير صالح أو غير مكتمل.');
    }
    final order = await requestManualPayment(
      academyId: academyId,
      courseId: courseId,
      method: method,
      evidence: evidence,
    );
    return {'type': 'checkout_order', ...order};
  }
}
,
    );
    if (!uuidPattern.hasMatch(orderId) ||
        !uuidPattern.hasMatch(enrollmentId) ||
        body['status'] != 'paid' ||
        body['paymentMethod'] != 'wallet' ||
        body['enrollmentCreated'] != true) {
      throw const FormatException(
        'لم يؤكد الخادم الدفع والتسجيل معاً؛ احتفظنا بمفتاح المحاولة للمراجعة الآمنة.',
      );
    }

    await _delete(storageKey);
    return Map<String, dynamic>.from(body);
  }

  Future<String> enroll({
    required String academyId,
    required String courseId,
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedCourseId = courseId.trim();
    final hasUnsafeIdentifier = (String value) =>
        value.isEmpty ||
        value.length > 128 ||
        value.contains(RegExp(r'[\x00-\x1F\x7F]'));
    if (hasUnsafeIdentifier(normalizedAcademyId) ||
        hasUnsafeIdentifier(normalizedCourseId)) {
      throw ArgumentError('رمز الأكاديمية أو الدورة غير صالح.');
    }

    final token = await _token();
    if (token == null) {
      throw Exception('سجّل الدخول أولاً للتسجيل في الدورة.');
    }

    final response = await _post(
          Uri.parse('$_base/api/v1/learning/enrollments'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'academyId': normalizedAcademyId,
            'courseId': normalizedCourseId,
          }),
        )
        .timeout(const Duration(seconds: 15));

    dynamic body;
    try {
      body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FormatException('تعذر قراءة استجابة التسجيل من الخادم.');
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'course_checkout_required' =>
          'هذه دورة مدفوعة؛ يجب إكمال طلب الدفع وانتظار اعتماد الأكاديمية قبل فتح المحتوى.',
        'enrollment_state_conflict' =>
          'حالة تسجيلك السابقة لا تسمح بإعادة التسجيل تلقائياً. تواصل مع إدارة الأكاديمية.',
        'published_course_not_found' => 'الدورة غير منشورة أو لم تعد متاحة.',
        _ => response.statusCode == 402
            ? 'هذه الدورة تتطلب إتمام الدفع أولاً.'
            : response.statusCode == 403
                ? 'يجب أن تكون عضواً فعالاً بصفة طالب في الأكاديمية للتسجيل.'
                : response.statusCode == 503
                    ? 'خدمة التسجيل غير متاحة حالياً. حاول لاحقاً.'
                    : (body is Map
                            ? (body['message'] ??
                                body['title'] ??
                                body['detail'] ??
                                code)
                            : null)
                        ?.toString() ??
                        'تعذر التسجيل في الدورة (HTTP ${response.statusCode})',
      };
      throw Exception(message);
    }

    if (body is! Map) {
      throw const FormatException('استجابة التسجيل لا تحتوي بيانات صالحة.');
    }

    final enrollmentId = body['enrollmentId']?.toString().trim() ?? '';
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (!uuidPattern.hasMatch(enrollmentId) ||
        body['academyId']?.toString() != normalizedAcademyId ||
        body['courseId']?.toString() != normalizedCourseId ||
        body['status']?.toString() != 'active') {
      throw const FormatException(
        'استجابة التسجيل ناقصة أو لا تطابق الأكاديمية والدورة المطلوبة.',
      );
    }

    await _storage.write(
      key: 'enrollment:$normalizedAcademyId:$normalizedCourseId',
      value: enrollmentId,
    );
    return enrollmentId;
  }

  Future<Map<String, dynamic>> startEnrollmentOrCheckout({
    required String academyId,
    required String courseId,
    required Map<String, dynamic> course,
    required String method,
    required String evidence,
  }) async {
    if (isExplicitlyFreeCoursePricing(course)) {
      final enrollmentId = await enroll(
        academyId: academyId,
        courseId: courseId,
      );
      return {'type': 'enrollment', 'enrollmentId': enrollmentId};
    }
    if (!hasValidPaidCoursePricing(course)) {
      throw Exception('تسعير هذه الدورة غير صالح أو غير مكتمل.');
    }
    final order = await requestManualPayment(
      academyId: academyId,
      courseId: courseId,
      method: method,
      evidence: evidence,
    );
    return {'type': 'checkout_order', ...order};
  }
}
