class StudentLanguageProfile {
  const StudentLanguageProfile({
    required this.nativeLanguage,
    required this.targetLanguage,
    required this.bridgeLanguage,
    this.showBridgeLanguage = true,
  }) : assert(nativeLanguage != targetLanguage),
       assert(nativeLanguage != bridgeLanguage),
       assert(targetLanguage != bridgeLanguage);

  final String nativeLanguage;
  final String targetLanguage;
  final String bridgeLanguage;
  final bool showBridgeLanguage;

  static const arabicToTurkish = StudentLanguageProfile(
    nativeLanguage: 'ar',
    targetLanguage: 'tr',
    bridgeLanguage: 'en',
    showBridgeLanguage: true,
  );

  List<String> get visibleLanguages => List.unmodifiable([
    nativeLanguage, targetLanguage,
    if (showBridgeLanguage) bridgeLanguage,
  ]);

  Map<String, dynamic> toJson() => {
    'nativeLanguage': nativeLanguage,
    'targetLanguage': targetLanguage,
    'bridgeLanguage': bridgeLanguage,
    'showBridgeLanguage': showBridgeLanguage,
    'visibleLanguages': visibleLanguages,
  };

  factory StudentLanguageProfile.fromJson(Map<String, dynamic> json) {
    final native = json['nativeLanguage'] as String? ?? 'ar';
    final target = json['targetLanguage'] as String? ?? 'tr';
    final bridge = json['bridgeLanguage'] as String? ?? 'en';
    final showBridge = json['showBridgeLanguage'] as bool? ?? true;
    if ([native, target, bridge].toSet().length != 3 ||
        [native, target, bridge].any((code) =>
          !RegExp(r'^[a-z]{2,3}(-[A-Z]{2})?$').hasMatch(code))) {
      throw const FormatException('إعدادات اللغات في ملف الطالب غير صالحة');
    }
    return StudentLanguageProfile(
      nativeLanguage: native, targetLanguage: target,
      bridgeLanguage: bridge, showBridgeLanguage: showBridge,
    );
  }

  Map<String, dynamic> visibleTranslations(Map<String, dynamic> translations) =>
      {for (final code in visibleLanguages)
        if (translations.containsKey(code)) code: translations[code]};
}
