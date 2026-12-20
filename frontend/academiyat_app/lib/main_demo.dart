import 'package:flutter/material.dart';

import 'screens/catalogue/guest_workspace_preview_page.dart';

/// Standalone MY ACADEMY demonstration build.
///
/// This entry point deliberately does not import API configuration,
/// authentication, payment, or remote data services. It opens directly into
/// the role selector and uses only synthetic in-memory demo content.
void main() {
  runApp(const MyAcademyDemoApp());
}

class MyAcademyDemoApp extends StatelessWidget {
  const MyAcademyDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MY ACADEMY · Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2457A7),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF75A7F5),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const GuestWorkspacePreviewPage(),
    );
  }
}
