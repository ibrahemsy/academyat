import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../auth/auth_page.dart';

class AdminReportsPage extends StatefulWidget {
  const AdminReportsPage({super.key});

  @override
  State<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends State<AdminReportsPage> {
  bool _loading = true;
  String? _error;
  int _academyCount = 0;
  int _courseCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await http
          .get(Uri.parse('$apiBaseUrl/api/v1/catalog/courses'))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل الفهرس (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final academies = decoded is Map ? (decoded['academies'] as List? ?? const []) : const [];
      final courses = decoded is Map ? (decoded['courses'] as List? ?? const []) : const [];
      setState(() {
        _academyCount = academies.length;
        _courseCount = courses.length;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تقارير سريعة'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        FilledButton(onPressed: _load, child: const Text('إعادة')),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      const Text('إحصائيات من الفهرس العام المنشور.'),
                      const SizedBox(height: 16),
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.apartment),
                          title: const Text('الأكاديميات المنشورة'),
                          trailing: Text('$_academyCount',
                              style: Theme.of(context).textTheme.headlineSmall),
                        ),
                      ),
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.menu_book),
                          title: const Text('الدورات المنشورة'),
                          trailing: Text('$_courseCount',
                              style: Theme.of(context).textTheme.headlineSmall),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'تقارير المدفوعات والعمولات التفصيلية تعتمد على تفعيل endpoints السوق على الخادم.',
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        onPressed: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                          );
                        },
                        child: const Text('الحساب'),
                      ),
                    ],
                  ),
      ),
    );
  }
}
