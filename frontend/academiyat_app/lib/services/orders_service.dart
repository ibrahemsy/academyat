import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';
import 'auth_service.dart';

class OrdersService {
  OrdersService({this.baseUrl, AuthService? auth, http.Client? client})
      : _auth = auth ?? AuthService(),
        _client = client;

  final String? baseUrl;
  final AuthService _auth;
  final http.Client? _client;

  Future<http.Response> _get(Uri uri, {Map<String, String>? headers}) =>
      _client == null ? http.get(uri, headers: headers) : _client!.get(uri, headers: headers);

  Future<http.Response> _post(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
  }) => _client == null
      ? http.post(uri, headers: headers, body: body)
      : _client!.post(uri, headers: headers, body: body);

  String get _base => baseUrl ?? apiBaseUrl;

  Future<String> _token() async {
    // Use the shared auth provider so order requests follow the same
    // session-recovery path as the rest of the application.
    final t = await _auth.ensureAccessToken();
    if (t == null || t.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return t;
  }

  List<Map<String, dynamic>> _parseOrderRows(Object? value, String message) {
    if (value is! List) throw FormatException(message);
    return value.map((item) {
      if (item is! Map) throw FormatException(message);
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  Future<({List<Map<String, dynamic>> orders, bool hasMore})> listMyOrdersPage({
    int limit = 50,
    int offset = 0,
  }) async {
    if (limit < 1 || limit > 100 || offset < 0 || offset > 1000000) {
      throw ArgumentError('معايير تقسيم قائمة الطلبات غير صالحة.');
    }
    final token = await _token();
    final uri = Uri.parse('$_base/api/v1/learning/orders').replace(
      queryParameters: {'limit': '$limit', 'offset': '$offset'},
    );
    final response = await _get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الطلبات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is List) {
      final rows = _parseOrderRows(decoded, 'صيغة قائمة الطلبات غير صحيحة.');
      return (orders: rows, hasMore: rows.length == limit);
    }
    if (decoded is! Map) {
      throw const FormatException('صيغة قائمة الطلبات غير صحيحة.');
    }
    final rows = _parseOrderRows(
      decoded['orders'],
      'صيغة قائمة الطلبات غير صحيحة.',
    );
    if (decoded['hasMore'] is! bool) {
      throw const FormatException('حقل متابعة صفحات الطلبات غير صحيح.');
    }
    final hasMore = decoded['hasMore'] as bool;
    if (hasMore && rows.isEmpty) {
      throw const FormatException(
        'استجابة الطلبات تشير إلى صفحات إضافية دون إرجاع سجلات.',
      );
    }
    return (orders: rows, hasMore: hasMore);
  }

  Future<List<Map<String, dynamic>>> listMyOrders() async {
    const pageSize = 100;
    const maximumPages = 100;
    final orders = <Map<String, dynamic>>[];
    var offset = 0;

    for (var pageNumber = 0; pageNumber < maximumPages; pageNumber++) {
      final token = await _token();
      final uri = Uri.parse('$_base/api/v1/learning/orders').replace(
        queryParameters: {
          'limit': '$pageSize',
          'offset': '$offset',
        },
      );
      final response = await _get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 404 && pageNumber == 0) return const [];
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل الطلبات (HTTP ${response.statusCode})');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final page = decoded is List
          ? _parseOrderRows(decoded, 'صيغة قائمة الطلبات غير صحيحة.')
          : decoded is Map
              ? _parseOrderRows(
                  decoded['orders'],
                  'صيغة قائمة الطلبات غير صحيحة.',
                )
              : throw const FormatException('صيغة قائمة الطلبات غير صحيحة.');
      orders.addAll(page);

      if (decoded is Map && decoded['hasMore'] is! bool) {
        throw const FormatException('حقل متابعة صفحات الطلبات غير صحيح.');
      }
      final hasMore = decoded is Map
          ? decoded['hasMore'] as bool
          : page.length == pageSize;
      if (!hasMore) return orders;
      if (page.isEmpty) {
        throw const FormatException('استجابة الطلبات تشير إلى صفحات إضافية دون إرجاع سجلات.');
      }
      offset += page.length;
    }

    // Do not silently present a truncated history as a complete result.
    throw Exception('قائمة الطلبات تتجاوز الحد الآمن للتحميل. استخدم العرض المرحلي.');
  }

  Future<Map<String, dynamic>> getOrder(String orderId) async {
    final normalizedOrderId = orderId.trim();
    final orderIdPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    if (!orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError.value(
        orderId,
        'orderId',
        'رقم الطلب يجب أن يكون UUID صالحاً.',
      );
    }
    final token = await _token();
    final response = await _get(
      Uri.parse('$_base/api/v1/learning/orders/${Uri.encodeComponent(normalizedOrderId)}'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الطلب (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة الطلب غير صحيحة');
    final order = Map<String, dynamic>.from(decoded);
    final orderIdValue = order['orderId'];
    final idValue = order['id'];
    if ((orderIdValue == null && idValue == null) ||
        (orderIdValue != null && orderIdValue is! String) ||
        (idValue != null && idValue is! String)) {
      throw const FormatException('استجابة الطلب لا تحتوي على رقم تعريف نصي صالح.');
    }
    if ((orderIdValue != null && orderIdValue != normalizedOrderId) ||
        (idValue != null && idValue != normalizedOrderId)) {
      throw const FormatException('استجابة الطلب لا تطابق رقم الطلب المطلوب.');
    }
    const allowedStatuses = {
      'pending_payment',
      'pending_manual_review',
      'paid',
      'failed',
      'cancelled',
      'partially_refunded',
      'refunded',
    };
    final status = order['status'];
    if (status is! String || !allowedStatuses.contains(status)) {
      throw const FormatException('حالة الطلب غير موجودة أو غير معروفة.');
    }
    return order;
  }

  Future<List<Map<String, dynamic>>> listAcademyPendingOrders(String academyId) async {
    final normalizedAcademyId = academyId.trim();
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
      throw ArgumentError.value(
        academyId,
        'academyId',
        'معرّف الأكاديمية مطلوب ويجب أن يكون صالحاً.',
      );
    }
    const pageSize = 100;
    const maximumPages = 100;
    final orders = <Map<String, dynamic>>[];
    var offset = 0;

    for (var pageNumber = 0; pageNumber < maximumPages; pageNumber++) {
      final token = await _token();
      final uri = Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders',
      ).replace(queryParameters: {
        'status': 'pending_manual_review',
        'limit': '$pageSize',
        'offset': '$offset',
      });
      final response = await _get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل طلبات الأكاديمية (HTTP ${response.statusCode})');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['orders'] is! List) {
        throw const FormatException('صيغة قائمة طلبات الأكاديمية غير صحيحة.');
      }
      final page = _parseOrderRows(
        decoded['orders'],
        'صيغة قائمة طلبات الأكاديمية غير صحيحة.',
      );
      if (decoded['hasMore'] is! bool) {
        throw const FormatException('حقل متابعة صفحات طلبات الأكاديمية غير صحيح.');
      }
      orders.addAll(page);

      final hasMore = decoded['hasMore'] as bool;
      if (!hasMore) return orders;
      if (page.isEmpty) {
        throw const FormatException('استجابة طلبات الأكاديمية تشير إلى صفحات إضافية دون إرجاع سجلات.');
      }
      offset += page.length;
    }

    throw Exception('طلبات الأكاديمية تتجاوز الحد الآمن للتحميل. استخدم العرض المرحلي.');
  }

  Future<void> reviewOrder({
    required String academyId,
    required String orderId,
    required String decision,
    String note = '',
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedOrderId = orderId.trim();
    final orderIdPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        !orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError(
        'معرّف الأكاديمية ورقم الطلب (UUID) مطلوبان ويجب أن يكونا صالحين.',
      );
    }
    if (decision != 'approve' && decision != 'reject') {
      throw ArgumentError.value(decision, 'decision', 'قرار المراجعة غير صالح.');
    }
    if (note.length > 1000 ||
        note.contains(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'))) {
      throw ArgumentError.value(note, 'note', 'ملاحظة المراجعة غير صالحة أو أطول من الحد المسموح.');
    }

    final token = await _token();
    final response = await _post(
      Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders/${Uri.encodeComponent(normalizedOrderId)}/manual-review',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'decision': decision, 'note': note}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('تعذر مراجعة الطلب (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map ||
        decoded['orderId']?.toString() != normalizedOrderId ||
        decoded['status'] != (decision == 'approve' ? 'paid' : 'failed')) {
      throw const FormatException(
        'استجابة مراجعة الدفع لا تطابق الطلب أو القرار المرسل.',
      );
    }
  }
}
,
    );
    if (!orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError.value(
        orderId,
        'orderId',
        'رقم الطلب يجب أن يكون UUID صالحاً.',
      );
    }
    final token = await _token();
    final response = await _get(
      Uri.parse('$_base/api/v1/learning/orders/${Uri.encodeComponent(normalizedOrderId)}'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الطلب (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة الطلب غير صحيحة');
    final order = Map<String, dynamic>.from(decoded);
    final orderIdValue = order['orderId'];
    final idValue = order['id'];
    if (orderIdValue == null && idValue == null) {
      throw const FormatException('استجابة الطلب لا تحتوي على رقم تعريف.');
    }
    if ((orderIdValue != null && orderIdValue.toString() != normalizedOrderId) ||
        (idValue != null && idValue.toString() != normalizedOrderId)) {
      throw const FormatException('استجابة الطلب لا تطابق رقم الطلب المطلوب.');
    }
    const allowedStatuses = {
      'pending_payment',
      'pending_manual_review',
      'paid',
      'failed',
      'cancelled',
      'partially_refunded',
      'refunded',
    };
    final status = order['status'];
    if (status is! String || !allowedStatuses.contains(status)) {
      throw const FormatException('حالة الطلب غير موجودة أو غير معروفة.');
    }
    return order;
  }

  Future<List<Map<String, dynamic>>> listAcademyPendingOrders(String academyId) async {
    final normalizedAcademyId = academyId.trim();
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\\x00-\\x1F\\x7F]'))) {
      throw ArgumentError.value(
        academyId,
        'academyId',
        'معرّف الأكاديمية مطلوب ويجب أن يكون صالحاً.',
      );
    }
    const pageSize = 100;
    const maximumPages = 100;
    final orders = <Map<String, dynamic>>[];
    var offset = 0;

    for (var pageNumber = 0; pageNumber < maximumPages; pageNumber++) {
      final token = await _token();
      final uri = Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders',
      ).replace(queryParameters: {
        'status': 'pending_manual_review',
        'limit': '$pageSize',
        'offset': '$offset',
      });
      final response = await _get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل طلبات الأكاديمية (HTTP ${response.statusCode})');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['orders'] is! List) {
        throw const FormatException('صيغة قائمة طلبات الأكاديمية غير صحيحة.');
      }
      final page = _parseOrderRows(
        decoded['orders'],
        'صيغة قائمة طلبات الأكاديمية غير صحيحة.',
      );
      if (decoded['hasMore'] is! bool) {
        throw const FormatException('حقل متابعة صفحات طلبات الأكاديمية غير صحيح.');
      }
      orders.addAll(page);

      final hasMore = decoded['hasMore'] as bool;
      if (!hasMore) return orders;
      if (page.isEmpty) {
        throw const FormatException('استجابة طلبات الأكاديمية تشير إلى صفحات إضافية دون إرجاع سجلات.');
      }
      offset += page.length;
    }

    throw Exception('طلبات الأكاديمية تتجاوز الحد الآمن للتحميل. استخدم العرض المرحلي.');
  }

  Future<void> reviewOrder({
    required String academyId,
    required String orderId,
    required String decision,
    String note = '',
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedOrderId = orderId.trim();
    final orderIdPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        !orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError(
        'معرّف الأكاديمية ورقم الطلب (UUID) مطلوبان ويجب أن يكونا صالحين.',
      );
    }
    if (decision != 'approve' && decision != 'reject') {
      throw ArgumentError.value(decision, 'decision', 'قرار المراجعة غير صالح.');
    }
    if (note.length > 1000 ||
        note.contains(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'))) {
      throw ArgumentError.value(note, 'note', 'ملاحظة المراجعة غير صالحة أو أطول من الحد المسموح.');
    }

    final token = await _token();
    final response = await _post(
      Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders/${Uri.encodeComponent(normalizedOrderId)}/manual-review',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'decision': decision, 'note': note}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('تعذر مراجعة الطلب (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map ||
        decoded['orderId']?.toString() != normalizedOrderId ||
        decoded['status'] != (decision == 'approve' ? 'paid' : 'failed')) {
      throw const FormatException(
        'استجابة مراجعة الدفع لا تطابق الطلب أو القرار المرسل.',
      );
    }
  }
}
,
    );
    if (!orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError.value(
        orderId,
        'orderId',
        'رقم الطلب يجب أن يكون UUID صالحاً.',
      );
    }
    final token = await _token();
    final response = await _get(
      Uri.parse('$_base/api/v1/learning/orders/${Uri.encodeComponent(normalizedOrderId)}'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الطلب (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة الطلب غير صحيحة');
    final order = Map<String, dynamic>.from(decoded);
    final orderIdValue = order['orderId'];
    final idValue = order['id'];
    if ((orderIdValue == null && idValue == null) ||
        (orderIdValue != null && orderIdValue is! String) ||
        (idValue != null && idValue is! String)) {
      throw const FormatException('استجابة الطلب لا تحتوي على رقم تعريف نصي صالح.');
    }
    if ((orderIdValue != null && orderIdValue != normalizedOrderId) ||
        (idValue != null && idValue != normalizedOrderId)) {
      throw const FormatException('استجابة الطلب لا تطابق رقم الطلب المطلوب.');
    }
    const allowedStatuses = {
      'pending_payment',
      'pending_manual_review',
      'paid',
      'failed',
      'cancelled',
      'partially_refunded',
      'refunded',
    };
    final status = order['status'];
    if (status is! String || !allowedStatuses.contains(status)) {
      throw const FormatException('حالة الطلب غير موجودة أو غير معروفة.');
    }
    return order;
  }

  Future<List<Map<String, dynamic>>> listAcademyPendingOrders(String academyId) async {
    final normalizedAcademyId = academyId.trim();
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
      throw ArgumentError.value(
        academyId,
        'academyId',
        'معرّف الأكاديمية مطلوب ويجب أن يكون صالحاً.',
      );
    }
    const pageSize = 100;
    const maximumPages = 100;
    final orders = <Map<String, dynamic>>[];
    var offset = 0;

    for (var pageNumber = 0; pageNumber < maximumPages; pageNumber++) {
      final token = await _token();
      final uri = Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders',
      ).replace(queryParameters: {
        'status': 'pending_manual_review',
        'limit': '$pageSize',
        'offset': '$offset',
      });
      final response = await _get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل طلبات الأكاديمية (HTTP ${response.statusCode})');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['orders'] is! List) {
        throw const FormatException('صيغة قائمة طلبات الأكاديمية غير صحيحة.');
      }
      final page = _parseOrderRows(
        decoded['orders'],
        'صيغة قائمة طلبات الأكاديمية غير صحيحة.',
      );
      if (decoded['hasMore'] is! bool) {
        throw const FormatException('حقل متابعة صفحات طلبات الأكاديمية غير صحيح.');
      }
      orders.addAll(page);

      final hasMore = decoded['hasMore'] as bool;
      if (!hasMore) return orders;
      if (page.isEmpty) {
        throw const FormatException('استجابة طلبات الأكاديمية تشير إلى صفحات إضافية دون إرجاع سجلات.');
      }
      offset += page.length;
    }

    throw Exception('طلبات الأكاديمية تتجاوز الحد الآمن للتحميل. استخدم العرض المرحلي.');
  }

  Future<void> reviewOrder({
    required String academyId,
    required String orderId,
    required String decision,
    String note = '',
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedOrderId = orderId.trim();
    final orderIdPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        !orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError(
        'معرّف الأكاديمية ورقم الطلب (UUID) مطلوبان ويجب أن يكونا صالحين.',
      );
    }
    if (decision != 'approve' && decision != 'reject') {
      throw ArgumentError.value(decision, 'decision', 'قرار المراجعة غير صالح.');
    }
    if (note.length > 1000 ||
        note.contains(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'))) {
      throw ArgumentError.value(note, 'note', 'ملاحظة المراجعة غير صالحة أو أطول من الحد المسموح.');
    }

    final token = await _token();
    final response = await _post(
      Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders/${Uri.encodeComponent(normalizedOrderId)}/manual-review',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'decision': decision, 'note': note}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('تعذر مراجعة الطلب (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map ||
        decoded['orderId']?.toString() != normalizedOrderId ||
        decoded['status'] != (decision == 'approve' ? 'paid' : 'failed')) {
      throw const FormatException(
        'استجابة مراجعة الدفع لا تطابق الطلب أو القرار المرسل.',
      );
    }
  }
}
,
    );
    if (!orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError.value(
        orderId,
        'orderId',
        'رقم الطلب يجب أن يكون UUID صالحاً.',
      );
    }
    final token = await _token();
    final response = await _get(
      Uri.parse('$_base/api/v1/learning/orders/${Uri.encodeComponent(normalizedOrderId)}'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الطلب (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة الطلب غير صحيحة');
    final order = Map<String, dynamic>.from(decoded);
    final orderIdValue = order['orderId'];
    final idValue = order['id'];
    if (orderIdValue == null && idValue == null) {
      throw const FormatException('استجابة الطلب لا تحتوي على رقم تعريف.');
    }
    if ((orderIdValue != null && orderIdValue.toString() != normalizedOrderId) ||
        (idValue != null && idValue.toString() != normalizedOrderId)) {
      throw const FormatException('استجابة الطلب لا تطابق رقم الطلب المطلوب.');
    }
    const allowedStatuses = {
      'pending_payment',
      'pending_manual_review',
      'paid',
      'failed',
      'cancelled',
      'partially_refunded',
      'refunded',
    };
    final status = order['status'];
    if (status is! String || !allowedStatuses.contains(status)) {
      throw const FormatException('حالة الطلب غير موجودة أو غير معروفة.');
    }
    return order;
  }

  Future<List<Map<String, dynamic>>> listAcademyPendingOrders(String academyId) async {
    final normalizedAcademyId = academyId.trim();
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\\x00-\\x1F\\x7F]'))) {
      throw ArgumentError.value(
        academyId,
        'academyId',
        'معرّف الأكاديمية مطلوب ويجب أن يكون صالحاً.',
      );
    }
    const pageSize = 100;
    const maximumPages = 100;
    final orders = <Map<String, dynamic>>[];
    var offset = 0;

    for (var pageNumber = 0; pageNumber < maximumPages; pageNumber++) {
      final token = await _token();
      final uri = Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders',
      ).replace(queryParameters: {
        'status': 'pending_manual_review',
        'limit': '$pageSize',
        'offset': '$offset',
      });
      final response = await _get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل طلبات الأكاديمية (HTTP ${response.statusCode})');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['orders'] is! List) {
        throw const FormatException('صيغة قائمة طلبات الأكاديمية غير صحيحة.');
      }
      final page = _parseOrderRows(
        decoded['orders'],
        'صيغة قائمة طلبات الأكاديمية غير صحيحة.',
      );
      if (decoded['hasMore'] is! bool) {
        throw const FormatException('حقل متابعة صفحات طلبات الأكاديمية غير صحيح.');
      }
      orders.addAll(page);

      final hasMore = decoded['hasMore'] as bool;
      if (!hasMore) return orders;
      if (page.isEmpty) {
        throw const FormatException('استجابة طلبات الأكاديمية تشير إلى صفحات إضافية دون إرجاع سجلات.');
      }
      offset += page.length;
    }

    throw Exception('طلبات الأكاديمية تتجاوز الحد الآمن للتحميل. استخدم العرض المرحلي.');
  }

  Future<void> reviewOrder({
    required String academyId,
    required String orderId,
    required String decision,
    String note = '',
  }) async {
    final normalizedAcademyId = academyId.trim();
    final normalizedOrderId = orderId.trim();
    final orderIdPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    if (normalizedAcademyId.isEmpty ||
        normalizedAcademyId.length > 128 ||
        normalizedAcademyId.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        !orderIdPattern.hasMatch(normalizedOrderId)) {
      throw ArgumentError(
        'معرّف الأكاديمية ورقم الطلب (UUID) مطلوبان ويجب أن يكونا صالحين.',
      );
    }
    if (decision != 'approve' && decision != 'reject') {
      throw ArgumentError.value(decision, 'decision', 'قرار المراجعة غير صالح.');
    }
    if (note.length > 1000 ||
        note.contains(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'))) {
      throw ArgumentError.value(note, 'note', 'ملاحظة المراجعة غير صالحة أو أطول من الحد المسموح.');
    }

    final token = await _token();
    final response = await _post(
      Uri.parse(
        '$_base/api/v1/admin/academies/${Uri.encodeComponent(normalizedAcademyId)}/orders/${Uri.encodeComponent(normalizedOrderId)}/manual-review',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'decision': decision, 'note': note}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('تعذر مراجعة الطلب (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map ||
        decoded['orderId']?.toString() != normalizedOrderId ||
        decoded['status'] != (decision == 'approve' ? 'paid' : 'failed')) {
      throw const FormatException(
        'استجابة مراجعة الدفع لا تطابق الطلب أو القرار المرسل.',
      );
    }
  }
}
