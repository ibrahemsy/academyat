import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';

const apiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

const certificatePageBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_CERTIFICATE_PAGE_URL',
  defaultValue: '',
);

Uri buildCertificatePageUri({
  required String apiUrl,
  required String certificateNumber,
  String? pageUrl,
}) {
  final normalizedApi = apiUrl.replaceFirst(RegExp(r'/+$'), '');
  final configuredPage = (pageUrl ?? '').trim();
  final page = configuredPage.isEmpty
      ? '$normalizedApi/certificate.html'
      : configuredPage;
  final parsedPage = Uri.parse(page);
  final queryParameters = Map<String, String>.from(parsedPage.queryParameters)
    ..['api'] = normalizedApi
    ..['code'] = certificateNumber;
  return parsedPage.replace(queryParameters: queryParameters);
}

double lessonPlaybackPercent(Duration position, Duration duration, {bool completed = false}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  return (position.inMilliseconds * 100 / duration.inMilliseconds)
      .clamp(0.0, 99.9).toDouble();
