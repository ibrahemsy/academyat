import 'package:flutter/material.dart';
import 'package:academiyat_app/screens/catalogue/guest_workspace_preview_page.dart';

void main() => runApp(const MyAcademyDemoApp());

class MyAcademyDemoApp extends StatelessWidget {
  const MyAcademyDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MY ACADEMY — معاينة',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3157A4),
        ),
      ),
      home: const GuestWorkspacePreviewPage(),
    );
  }
}
