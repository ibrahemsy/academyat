import 'package:flutter/material.dart';

import '../../models/catalogue.dart';
import '../../services/catalogue_service.dart';
import '../auth/auth_page.dart';

class AdminReportsPage extends StatefulWidget {
  const AdminReportsPage({this.loadCatalogue, super.key});

  /// Optional data source for deterministic widget tests.
  final Future<Catalogue> Function()? loadCatalogue;

  @override
  State<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends State<AdminReportsPage> {
  late Future<Catalogue> _catalogue;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _catalogue = _load();
  }

  Future<Catalogue> _load() {
    return widget.loadCatalogue?.call() ?? CatalogueService().load();
  }

  void _refresh() {
    setState(() { _catalogue = _load(); });
  }

  String _stageLabel(String? stage) => switch (stage) {
        'basic' => 'التعليم الأساسي',
        'secondary' => 'التعليم الثانوي',
        'university' => 'التعليم الجامعي',
        'professional' => 'التعليم المهني',
        _ => 'غير مصنف',
      };

  String _courseTitle(Map<String, dynamic> course) {
    final title = course['title'];
    if (title is Map) {
      return (title['ar'] ?? title['en'] ?? course['id'] ?? 'دورة').toString();
    }
    return (title ?? course['id'] ?? 'دورة').toString();
  }

  String _courseSearchText(
    Map<String, dynamic> course,
    Map<String, String> academiesById,
  ) {
    final title = course['title'];
    final titleValues = title is Map
        ? title.values.map((value) => value?.toString() ?? '')
        : [title?.toString() ?? ''];
    final academyId = course['academyId']?.toString() ?? '';
    final searchable = [
      ...titleValues,
      course['id']?.toString() ?? '',
      academyId,
      academiesById[academyId] ?? '',
    ];
    return searchable.join(' ').toLowerCase();
  }

  String _academyTitle(
    Map<String, dynamic> course,
    Map<String, String> academiesById,
  ) {
    final academyId = course['academyId']?.toString() ?? '';
    return academiesById[academyId] ??
        (academyId.isEmpty ? 'أكاديمية غير محددة' : academyId);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تقارير الأكاديمية'),
          actions: [
            IconButton(
              tooltip: 'تحديث التقارير',
              icon: const Icon(Icons.refresh),
              onPressed: _refresh,
            ),
          ],
        ),
        body: FutureBuilder<Catalogue>(
          future: _catalogue,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.analytics_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        snapshot.error.toString().replaceFirst('Exception: ', ''),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة تحميل التقارير'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final catalogue = snapshot.data!;
            final academiesById = {
              for (final academy in catalogue.academies) academy.id: academy.arabicTitle,
            };
            final academySearchById = {
              for (final academy in catalogue.academies)
                academy.id: academy.title.values
                    .map((value) => value?.toString() ?? '')
                    .where((value) => value.isNotEmpty)
                    .join(' '),
            };
            final normalizedQuery = _query.trim().toLowerCase();
            final courses = catalogue.courses.where((course) {
              if (normalizedQuery.isEmpty) return true;
              return _courseSearchText(course, academySearchById)
                  .contains(normalizedQuery);
            }).toList();

            final stageCounts = <String, int>{};
            for (final course in catalogue.courses) {
              final stage = course['stage']?.toString() ?? 'other';
              stageCounts.update(stage, (count) => count + 1, ifAbsent: () => 1);
            }

            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'نظرة عامة على المحتوى المنشور',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'ملخص مباشر من فهرس الأكاديميات والدورات، مع إمكانية البحث في المحتوى.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cardWidth = constraints.maxWidth < 560
                        ? constraints.maxWidth
                        : (constraints.maxWidth - 12) / 2;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: cardWidth,
                          child: _metricCard(
                            context,
                            icon: Icons.apartment_outlined,
                            label: 'الأكاديميات المنشورة',
                            value: catalogue.academies.length.toString(),
                          ),
                        ),
                        SizedBox(
                          width: cardWidth,
                          child: _metricCard(
                            context,
                            icon: Icons.menu_book_outlined,
                            label: 'الدورات المنشورة',
                            value: catalogue.courses.length.toString(),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 20),
                Text('توزيع الدورات حسب المرحلة', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                if (stageCounts.isEmpty)
                  const Text('لا توجد بيانات دورات لعرض التوزيع.')
                else
                  for (final entry in stageCounts.entries)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.pie_chart_outline),
                        title: Text(_stageLabel(entry.key)),
                        trailing: Text(
                          entry.value.toString(),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                const SizedBox(height: 20),
                Text('الدورات المنشورة', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('reports-course-search'),
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    labelText: 'ابحث باسم الدورة أو الأكاديمية',
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'مسح البحث',
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(() => _query = ''),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Text('النتائج: ${courses.length} من ${catalogue.courses.length}'),
                if (courses.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: Text('لا توجد دورات مطابقة لعبارة البحث.')),
                  )
                else
                  for (final course in courses)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.menu_book_outlined),
                        ),
                        title: Text(_courseTitle(course)),
                        subtitle: Text(
                          '${_academyTitle(course, academiesById)}'
                          ' · ${_stageLabel(course['stage']?.toString())}',
                        ),
                        trailing: const Icon(Icons.description_outlined),
                      ),
                    ),
                const SizedBox(height: 20),
                const Divider(),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                    );
                  },
                  icon: const Icon(Icons.manage_accounts_outlined),
                  label: const Text('إدارة الحساب'),
                ),
                const SizedBox(height: 8),
                Text(
                  'ملاحظة: هذه التقارير تلخص بيانات الفهرس المنشور؛ تقارير الإيرادات والمدفوعات التفصيلية تتطلب صلاحيات وتقارير مالية مخصصة.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _metricCard(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(child: Icon(icon)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                  Text(value, style: Theme.of(context).textTheme.headlineMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
