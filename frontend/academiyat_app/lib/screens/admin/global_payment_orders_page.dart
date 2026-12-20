import 'package:flutter/material.dart';
import '../../models/academy.dart';
import '../../models/catalogue.dart';
import '../../services/catalogue_service.dart';
import 'payment_orders_page.dart';

typedef GlobalAcademyCatalogueLoader = Future<Catalogue> Function();

class GlobalPaymentOrdersPage extends StatefulWidget {
  const GlobalPaymentOrdersPage({this.loadCatalogue, super.key});

  final GlobalAcademyCatalogueLoader? loadCatalogue;

  @override
  State<GlobalPaymentOrdersPage> createState() => _GlobalPaymentOrdersPageState();
}

class _GlobalPaymentOrdersPageState extends State<GlobalPaymentOrdersPage> {
  final CatalogueService _catalogueService = CatalogueService();
  late Future<Catalogue> _catalogue;

  @override
  void initState() {
    super.initState();
    _catalogue = widget.loadCatalogue?.call() ??
        _catalogueService.load(allowCacheFallback: false);
  }

  void _reload() {
    setState(() {
      _catalogue = widget.loadCatalogue?.call() ??
          _catalogueService.load(allowCacheFallback: false);
    });
  }

  String _academyName(Academy academy) {
    final arabic = academy.arabicTitle.trim();
    final english = academy.englishTitle.trim();
    if (arabic.isNotEmpty && arabic != academy.id) return arabic;
    if (english.isNotEmpty && english != academy.id) return english;
    return academy.id;
  }

  void _openOrders(Academy academy) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AcademyPaymentOrdersPage(academyId: academy.id),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مركز طلبات الدفع'),
          actions: [
            IconButton(
              tooltip: 'تحديث قائمة الأكاديميات',
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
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
                      const Icon(Icons.cloud_off_outlined, size: 44),
                      const SizedBox(height: 12),
                      const Text('تعذر تحميل قائمة الأكاديميات.'),
                      const SizedBox(height: 8),
                      Text(
                        snapshot.error.toString().replaceFirst('Exception: ', ''),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _reload,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final academies = snapshot.data?.academies ?? const <Academy>[];
            if (academies.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('لا توجد أكاديميات متاحة في الفهرس حالياً.'),
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'اختر الأكاديمية لعرض طلبات الدفع ومراجعة إثباتات التحويل أو الدفع الحضوري.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  'الأكاديميات المتاحة: ${academies.length}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final academy in academies)
                  Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.school_outlined),
                      ),
                      title: Text(_academyName(academy)),
                      subtitle: Text(academy.id),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => _openOrders(academy),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
