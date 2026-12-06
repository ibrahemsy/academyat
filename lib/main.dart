import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AcademiyatApp());
}

class AcademiyatApp extends StatelessWidget {
  const AcademiyatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'أكاديميات',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457A6)),
        useMaterial3: true,
        fontFamily: 'Arial',
      ),
      home: const AcademiyatHomePage(),
    );
  }
}

class AcademiyatHomePage extends StatelessWidget {
  const AcademiyatHomePage({super.key});

  static const sections = <({String title, String subtitle, IconData icon})>[
    (title: 'التعليم الأساسي', subtitle: 'المناهج والمهارات الأساسية', icon: Icons.menu_book),
    (title: 'التعليم الثانوي', subtitle: 'المسارات العلمية والأدبية والمهنية', icon: Icons.school),
    (title: 'التعليم الجامعي', subtitle: 'الكليات والاختصاصات الجامعية', icon: Icons.account_balance),
    (title: 'الدورات المهنية', subtitle: 'التدريب والتطوير المستمر', icon: Icons.workspace_premium),
  ];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('أكاديميات')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('منصة تعليمية موحدة', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text('اختر المرحلة أو التخصص للوصول إلى المناهج والدورات.'),
            const SizedBox(height: 20),
            for (final section in sections)
              Card(
                child: ListTile(
                  leading: Icon(section.icon, size: 32),
                  title: Text(section.title),
                  subtitle: Text(section.subtitle),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {},
                ),
              ),
          ],
        ),
      ),
    );
  }
}
