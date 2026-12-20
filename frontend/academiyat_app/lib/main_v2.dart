/// Academiyat client – structured version (v2).
/// Global visual language: calm academic navy, teal accents and warm surfaces.
import 'package:flutter/material.dart';
import 'screens/catalogue/home_page.dart';
import 'screens/auth/forgot_password_page.dart';
import 'screens/auth/email_verification_page.dart';

void main() {
  runApp(const AcademiyatAppV2());
}

class AcademiyatAppV2 extends StatelessWidget {
  const AcademiyatAppV2({super.key});

  static const _navy = Color(0xFF142B4A);
  static const _blue = Color(0xFF2457A7);
  static const _teal = Color(0xFF168C83);
  static const _canvas = Color(0xFFF5F7FB);

  ThemeData _buildTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _blue,
      brightness: Brightness.light,
    ).copyWith(
      primary: _blue,
      secondary: _teal,
      surface: Colors.white,
      onSurface: _navy,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: _canvas,
      visualDensity: VisualDensity.standard,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: _navy,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: _navy,
          fontSize: 19,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: _navy),
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          color: _navy,
          fontSize: 30,
          height: 1.2,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
        ),
        headlineMedium: TextStyle(
          color: _navy,
          fontSize: 25,
          height: 1.25,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        titleLarge: TextStyle(
          color: _navy,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          color: _navy,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: TextStyle(fontSize: 15, height: 1.55),
        bodyMedium: TextStyle(fontSize: 14, height: 1.5),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDCE3ED)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDCE3ED)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _blue, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          side: const BorderSide(color: Color(0xFFD5DFEB)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: const Color(0xFFE7F0FF),
        side: const BorderSide(color: Color(0xFFDCE3ED)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: const TextStyle(fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFFE7ECF2),
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'أكاديميات',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      home: switch ((
        Uri.base.queryParameters['emailVerificationToken'],
        Uri.base.queryParameters['token'],
      )) {
        (final String token, _) when token.isNotEmpty =>
          EmailVerificationPage(
            initialToken: token,
            onComplete: (_) => const AcademiyatHomePage(),
          ),
        (_, final String token) when token.isNotEmpty =>
          ForgotPasswordPage(initialToken: token),
        _ => const AcademiyatHomePage(),
      },
    );
  }
}
