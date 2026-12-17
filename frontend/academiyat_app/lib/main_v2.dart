/// Academiyat client – structured version (v2)
/// This is the cleaner entry point built by extracting logic from the monolithic main.dart.
/// Keep the original main.dart for comparison until migration is complete.

import 'package:flutter/material.dart';
import 'screens/catalogue/home_page.dart';
import 'screens/auth/forgot_password_page.dart';

void main() {
  runApp(const AcademiyatAppV2());
}

class AcademiyatAppV2 extends StatelessWidget {
  const AcademiyatAppV2({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MY ACADEMY',
      // Developer: ابراهيم زينب
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457A7)),
        useMaterial3: true,
      ),
      // Email reset links open the same Flutter web app with ?token=... .
      home: switch (Uri.base.queryParameters['token']) {
        final String token when token.isNotEmpty =>
          ForgotPasswordPage(initialToken: token),
        _ => const AcademiyatHomePage(),
      },
    );
  }
}
