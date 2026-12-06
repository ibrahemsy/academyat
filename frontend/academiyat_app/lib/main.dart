import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';
import 'educator_profile_review_page.dart';

const apiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

const paymentReturnUrl = String.fromEnvironment(
  'ACADEMIYAT_PAYMENT_RETURN_URL',
  defaultValue: '',
);

const certificatePageBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_CERTIFICATE_PAGE_URL',
  defaultValue: '',
);

Uri? buildCreatorReferralShareUri({Uri? baseUri, required String code}) {
  if (!RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(code)) return null;
  final base = baseUri ?? Uri.base;
  if (!base.hasAuthority || (base.scheme != 'https' && base.scheme != 'http')) {
    return null;
  }
  return base.replace(
    queryParameters: {...base.queryParameters, 'ref': code.toLowerCase()},
    fragment: '',
  );
}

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
  return Uri.parse(page).replace(queryParameters: {
    'api': normalizedApi,
    'code': certificateNumber,
  });
}

double lessonPlaybackPercent(Duration position, Duration duration, {bool completed = false}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  return (position.inMilliseconds * 100 / duration.inMilliseconds)
      .clamp(0.0, 99.9).toDouble();
}

List<String> missingAssessmentQuestionIds(
  Iterable<Map<String, dynamic>> questions,
  Map<String, Set<String>> answers,
) {
  final missing = <String>[];
  for (final question in questions) {
    final id = question['id']?.toString() ?? '';
    if (id.isEmpty) continue;
    final selected = answers[id] ?? const <String>{};
    final type = question['type']?.toString() ?? 'single_choice';
    final answered = type == 'short_answer'
        ? selected.any((value) => value.trim().isNotEmpty)
        : selected.isNotEmpty;
    if (!answered) missing.add(id);
  }
  return missing;
}

double enrollmentProgressPercent(Map<String, dynamic> enrollment) {
  final value = enrollment['averageProgressPercent'];
  if (value is! num) return 0;
  return value.toDouble().clamp(0.0, 100.0).toDouble();
}

bool canContinueEnrollment(Map<String, dynamic> enrollment) {
  final status = enrollment['status']?.toString();
  return status == 'active' || status == 'completed';
}

bool canRequestEnrollmentCertificate(Map<String, dynamic> enrollment) {
  final status = enrollment['status']?.toString();
  return status == 'active' || status == 'completed';
}

double calculateWeightedLearningProgress(
  Iterable<Map<String, dynamic>> enrollments,
) {
  var totalLessons = 0;
  var weightedProgress = 0.0;
  for (final enrollment in enrollments) {
    final tracked = (enrollment['trackedLessons'] as num?)?.toInt() ?? 0;
    if (tracked <= 0) continue;
    final progress = ((enrollment['averageProgressPercent'] as num?)?.toDouble() ?? 0)
        .clamp(0.0, 100.0).toDouble();
    totalLessons += tracked;
    weightedProgress += tracked * progress;
  }
  return totalLessons == 0 ? 0 : weightedProgress / totalLessons;
}

void main() {
  runApp(const AcademiyatApp());
}

class AcademiyatApp extends StatelessWidget {
  const AcademiyatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'أكاديميات | Academiyat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457A7)),
        useMaterial3: true,
      ),
      home: const AcademiyatHomePage(),
    );
  }
}

class Academy {
  const Academy({required this.id, required this.title, required this.stage});

  final String id;
  final Map<String, dynamic> title;
  final String stage;

  factory Academy.fromJson(Map<String, dynamic> json) => Academy(
        id: json['id'] as String,
        title: Map<String, dynamic>.from(json['title'] as Map? ?? const {}),
        stage: json['stage'] as String? ?? 'professional',
      );

  String get arabicTitle => title['ar'] as String? ?? id;
}

class Catalogue {
  const Catalogue({required this.academies, required this.courses});

  final List<Academy> academies;
  final List<Map<String, dynamic>> courses;

  factory Catalogue.fromJson(Map<String, dynamic> json) => Catalogue(
        academies: (json['academies'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Academy.fromJson(Map<String, dynamic>.from(item)))
            .toList(),
        courses: (json['courses'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(),
      );
}

class CreatorMarketplaceCatalogService {
  Future<List<Map<String,dynamic>>> load() async {
    final response=await http.get(Uri.parse('$apiBaseUrl/api/v1/creator/catalog/courses'))
        .timeout(const Duration(seconds:15));
    if(response.statusCode!=200){
      throw Exception('تعذر تحميل دورات المدرّسين المستقلين (HTTP ${response.statusCode})');
    }
    final decoded=jsonDecode(utf8.decode(response.bodyBytes));
    if(decoded is! List)throw const FormatException('صيغة فهرس الدورات المستقلة غير صحيحة');
    return decoded.whereType<Map>()
        .map((item)=>Map<String,dynamic>.from(item)).toList();
  }
}

class CatalogueService {
  Future<Catalogue> load() async {
    final response = await http
        .get(Uri.parse('$apiBaseUrl/api/v1/catalog/courses'))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الفهرس (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('صيغة فهرس الأكاديميات غير صحيحة');
    }
    return Catalogue.fromJson(decoded);
  }
}

class AcademiyatHomePage extends StatefulWidget {
  const AcademiyatHomePage({super.key});

  @override
  State<AcademiyatHomePage> createState() => _AcademiyatHomePageState();
}

class _AcademiyatHomePageState extends State<AcademiyatHomePage> {
  int _selectedIndex = 0;
  String _searchQuery = '';
  String? _selectedAcademyId;
  late Future<Catalogue> _catalogueFuture;
  late Future<List<Map<String,dynamic>>> _creatorCoursesFuture;

  static const _sections = <({String title, IconData icon, String subtitle})>[
    (title: 'الرئيسية', icon: Icons.home_outlined, subtitle: 'منصة تعليمية موحدة لجميع المراحل والتخصصات'),
    (title: 'التعليم الأساسي', icon: Icons.school_outlined, subtitle: 'المراحل والصفوف والمناهج الأساسية'),
    (title: 'التعليم الثانوي', icon: Icons.menu_book_outlined, subtitle: 'المسارات العامة والعلمية والأدبية والمهنية'),
    (title: 'التعليم الجامعي', icon: Icons.account_balance_outlined, subtitle: 'الكليات والاختصاصات والبرامج الجامعية'),
    (title: 'الدورات المهنية', icon: Icons.workspace_premium_outlined, subtitle: 'التدريب والمهارات والتطوير المهني'),
  ];

  @override
  void initState() {
    super.initState();
    _catalogueFuture = CatalogueService().load();
    _creatorCoursesFuture = CreatorMarketplaceCatalogService().load();
  }

  void _reloadCatalogue() {
    setState(() {
      _catalogueFuture = CatalogueService().load();
      _creatorCoursesFuture = CreatorMarketplaceCatalogService().load();
    });
  }

  void _reloadCreatorCourses() {
    setState(()=>_creatorCoursesFuture=CreatorMarketplaceCatalogService().load());
  }

  void _openCreatorCourse(Map<String,dynamic> course) {
    final id=course['id']?.toString()??'';
    final slug=course['publicSlug']?.toString()??'';
    if(id.isEmpty||slug.isEmpty)return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder:(_)=>CreatorMarketplaceCoursePage(courseId:id,publicSlug:slug),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 760;
    final selected = _sections[_selectedIndex];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('أكاديميات'),
          actions: [
            IconButton(
              tooltip: 'تسجيل الدخول والحساب',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const AuthPage(),
              )),
              icon: const Icon(Icons.account_circle_outlined),
            ),
            IconButton(
              tooltip: 'دوراتي المسجلة',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const CreatorMarketplaceEnrollmentsPage(),
              )),
              icon: const Icon(Icons.library_books_outlined),
            ),
            IconButton(
              tooltip: 'تحديث المحتوى',
              onPressed: _reloadCatalogue,
              icon: const Icon(Icons.refresh),
            ),
            const SizedBox(width: 8),
          ],
        ),
        drawer: compact
            ? Drawer(
                child: SafeArea(
                  child: _Navigation(
                    selectedIndex: _selectedIndex,
                    onSelected: (index) {
                      setState(() => _selectedIndex = index);
                      Navigator.pop(context);
                    },
                  ),
                ),
              )
            : null,
        body: Row(
          children: [
            if (!compact)
              SizedBox(
                width: 260,
                child: _Navigation(
                  selectedIndex: _selectedIndex,
                  onSelected: (index) => setState(() => _selectedIndex = index),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(selected.title, style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(selected.subtitle, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 24),
                  FutureBuilder<Catalogue>(
                    future: _catalogueFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(48),
                            child: CircularProgressIndicator(),
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        return _StatusCard(
                          icon: Icons.cloud_off_outlined,
                          title: 'تعذر الاتصال بفهرس الأكاديميات',
                          message: '${snapshot.error}\nعنوان API: $apiBaseUrl',
                          action: FilledButton.icon(
                            onPressed: _reloadCatalogue,
                            icon: const Icon(Icons.refresh),
                            label: const Text('إعادة المحاولة'),
                          ),
                        );
                      }

                      final catalogue = snapshot.data!;
                      final selectedStage = switch (_selectedIndex) {
                        1 => 'basic',
                        2 => 'secondary',
                        3 => 'university',
                        4 => 'professional',
                        _ => null,
                      };
                      final visibleCourses = filterCourseCatalogue(
                        catalogue.courses,
                        stage: selectedStage,
                        academyId: _selectedAcademyId,
                        query: _searchQuery,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _StatusCard(
                            icon: Icons.cloud_done_outlined,
                            title: 'تم الاتصال بالخادم',
                            message: 'تم تحميل فهرس الأكاديميات بنجاح. يتم تحميل ملفات كل دورة ومستوى عند فتحها فقط.',
                          ),
                          const SizedBox(height: 20),
                          Text('الأكاديميات', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 12),
                          if (catalogue.academies.isEmpty)
                            const Text('لا توجد أكاديميات منشورة في الفهرس حالياً.')
                          else
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final columns = constraints.maxWidth > 1000
                                    ? 3
                                    : constraints.maxWidth > 600
                                        ? 2
                                        : 1;
                                return GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: catalogue.academies.length,
                                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio: 2.5,
                                  ),
                                  itemBuilder: (context, index) {
                                    final academy = catalogue.academies[index];
                                    return Card(
                                      child: ListTile(
                                        leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                        title: Text(academy.arabicTitle),
                                        subtitle: Text(academy.id),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          const SizedBox(height: 24),
                          DropdownButtonFormField<String?>(
                            value: _selectedAcademyId,
                            decoration: const InputDecoration(
                              labelText: 'تصفية حسب الأكاديمية',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.school_outlined),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('جميع الأكاديميات'),
                              ),
                              ...catalogue.academies.map((academy) =>
                                DropdownMenuItem<String?>(
                                  value: academy.id,
                                  child: Text(academy.arabicTitle),
                                ),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _selectedAcademyId = value),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            textInputAction: TextInputAction.search,
                            onChanged: (value) => setState(() => _searchQuery = value),
                            decoration: InputDecoration(
                              labelText: 'ابحث عن دورة أو تخصص',
                              hintText: 'اسم الدورة أو وصفها أو رمزها',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _searchQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'مسح البحث',
                                      onPressed: () => setState(() => _searchQuery = ''),
                                      icon: const Icon(Icons.clear),
                                    ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text('الدورات المتاحة: ${visibleCourses.length}',
                              style: Theme.of(context).textTheme.titleMedium),
                          if (visibleCourses.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('سيتم عرض الدورات عند إضافتها إلى الفهرس واعتماد نشرها.'),
                            )
                          else
                            ...visibleCourses.map((course) {
                              final academyId = course['academyId'] as String? ?? 'programming';
                              final courseId = course['id'] as String? ?? '';
                              return Card(
                                child: ListTile(
                                  leading: const Icon(Icons.menu_book_outlined),
                                  title: Text(_localizedText(course['title']) ?? courseId),
                                  subtitle: Text('${course['levelCount'] ?? 0} مستويات • ${course['status'] ?? 'draft'}'),
                                  trailing: const Icon(Icons.chevron_left),
                                  onTap: courseId.isEmpty ? null : () {
                                    Navigator.of(context).push(MaterialPageRoute<void>(
                                      builder: (_) => CourseDetailPage(
                                        academyId: academyId,
                                        courseId: courseId,
                                      ),
                                    ));
                                  },
                                ),
                              );
                            }),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height:28),
                  _CreatorMarketplaceSection(
                    future:_creatorCoursesFuture,
                    searchQuery:_searchQuery,
                    onRetry:_reloadCreatorCourses,
                    onCourseTap:_openCreatorCourse,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreatorMarketplaceSection extends StatelessWidget {
  const _CreatorMarketplaceSection({
    required this.future,
    required this.searchQuery,
    required this.onRetry,
    required this.onCourseTap,
  });
  final Future<List<Map<String,dynamic>>> future;
  final String searchQuery;
  final VoidCallback onRetry;
  final ValueChanged<Map<String,dynamic>> onCourseTap;

  @override
  Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,
    children:[
      Text('دورات المدرّسين والمدرّبين المستقلين',
          style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('تعرّف على الدورات المنشورة من المدرّسين الخصوصيين والمدرّبين والمحاضرين وصنّاع المحتوى.'),
      const SizedBox(height:12),
      FutureBuilder<List<Map<String,dynamic>>>(
        future:future,
        builder:(context,snapshot){
          if(snapshot.connectionState==ConnectionState.waiting){
            return const Center(child:CircularProgressIndicator());
          }
          if(snapshot.hasError){
            return _StatusCard(
              icon:Icons.cloud_off_outlined,
              title:'تعذر تحميل الدورات المستقلة',
              message:snapshot.error.toString(),
              action:TextButton.icon(
                onPressed:onRetry,
                icon:const Icon(Icons.refresh),
                label:const Text('إعادة المحاولة'),
              ),
            );
          }
          final query=searchQuery.trim().toLowerCase();
          final filtered=(snapshot.data??[]).where((course){
            if(query.isEmpty)return true;
            final text=[
              course['title']?.toString()??'',
              course['description']?.toString()??'',
              course['creatorDisplayName']?.toString()??'',
              course['languageCode']?.toString()??'',
            ].join(' ').toLowerCase();
            return text.contains(query);
          }).toList();
          if(filtered.isEmpty){
            return const Padding(
              padding:EdgeInsets.symmetric(vertical:12),
              child:Text('لا توجد دورات مستقلة منشورة تطابق البحث حالياً.'),
            );
          }
          return Column(
            children:filtered.map((course)=>Card(
              child:ListTile(
                leading:const CircleAvatar(child:Icon(Icons.person_outline)),
                title:Text(course['title']?.toString()??'دورة تعليمية'),
                subtitle:Text(
                  'بواسطة ${course['creatorDisplayName']??'مدرّس مستقل'} • ${course['levelCount']??0} مستويات • ${course['languageCode']??'—'}\n'
                  '${course['description']??''}',
                  maxLines:3,overflow:TextOverflow.ellipsis,
                ),
                isThreeLine:true,
                trailing:const Icon(Icons.chevron_left),
                onTap:()=>onCourseTap(course),
              ),
            )).toList(),
          );
        },
      ),
    ],
  );
}

class CreatorPublicProfilePage extends StatefulWidget {
  const CreatorPublicProfilePage({super.key,required this.publicSlug});
  final String publicSlug;
  @override
  State<CreatorPublicProfilePage> createState()=>_CreatorPublicProfilePageState();
}

class _CreatorPublicProfilePageState extends State<CreatorPublicProfilePage>{
  late Future<Map<String,dynamic>> _future;
  @override
  void initState(){super.initState();_future=_load();}
  Future<Map<String,dynamic>> _load() async{
    final slug=Uri.encodeComponent(widget.publicSlug);
    final responses=await Future.wait([
      http.get(Uri.parse('$apiBaseUrl/api/v1/creator/$slug/educator-profile')).timeout(const Duration(seconds:15)),
      http.get(Uri.parse('$apiBaseUrl/api/v1/creator/$slug/courses')).timeout(const Duration(seconds:15)),
    ]);
    if(responses[0].statusCode!=200)throw Exception('تعذر تحميل ملف المدرّس');
    if(responses[1].statusCode!=200)throw Exception('تعذر تحميل دورات المدرّس');
    final profileJson=jsonDecode(utf8.decode(responses[0].bodyBytes));
    final coursesJson=jsonDecode(utf8.decode(responses[1].bodyBytes));
    if(profileJson is! Map||coursesJson is! List)throw const FormatException('بيانات ملف المدرّس غير صحيحة');
    return {'profile':Map<String,dynamic>.from(profileJson),'courses':coursesJson};
  }
  String _title(dynamic value){
    if(value is Map)return (value['ar']??value['en']??'').toString();
    return value?.toString()??'';
  }
  @override
  Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('ملف المدرّس ودوراته')),
      body:FutureBuilder<Map<String,dynamic>>(
        future:_future,
        builder:(context,snapshot){
          if(snapshot.connectionState!=ConnectionState.done)
            return const Center(child:CircularProgressIndicator());
          if(snapshot.hasError)
            return Center(child:Padding(
              padding:const EdgeInsets.all(24),
              child:Text(snapshot.error.toString(),textAlign:TextAlign.center),
            ));
          final data=snapshot.data!;
          final profile=data['profile'] as Map;
          final courses=data['courses'] as List;
          return ListView(
            padding:const EdgeInsets.all(16),
            children:[
              Card(child:Padding(
                padding:const EdgeInsets.all(18),
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(profile['displayName']?.toString()??'مدرّس مستقل',
                    style:Theme.of(context).textTheme.headlineSmall),
                  if((profile['biography']?.toString()??'').trim().isNotEmpty)
                    Padding(padding:const EdgeInsets.only(top:8),child:Text(profile['biography'].toString())),
                  const SizedBox(height:8),
                  Text('الخبرة: ${profile['experienceYears']??'—'} سنة'),
                  Text('اللغات: ${(profile['languages'] as List? ?? const []).join('، ')}'),
                ]),
              )),
              const SizedBox(height:16),
              Text('الدورات المنشورة (${courses.length})',style:Theme.of(context).textTheme.titleLarge),
              if(courses.isEmpty)
                const Padding(padding:EdgeInsets.all(20),child:Text('لا توجد دورات منشورة ومتاحة حالياً.')),
              ...courses.whereType<Map>().map((course)=>Card(
                child:ListTile(
                  leading:const Icon(Icons.menu_book_outlined),
                  title:Text(_title(course['title']).isEmpty?'دورة تعليمية':_title(course['title'])),
                  subtitle:Text('${course['levelCount']??0} مستويات • ${course['languageCode']??'—'}'),
                  trailing:const Icon(Icons.arrow_back_ios_new,size:16),
                  onTap:()=>Navigator.of(context).push(MaterialPageRoute<void>(
                    builder:(_)=>CreatorMarketplaceCoursePage(
                      courseId:course['courseId']?.toString()??course['id']?.toString()??'',
                      publicSlug:widget.publicSlug,
                    ),
                  )),
                ),
              )),
            ],
          );
        },
      ),
    ),
  );
}

class CreatorMarketplaceCoursePage extends StatefulWidget {
  const CreatorMarketplaceCoursePage({super.key,required this.courseId,required this.publicSlug});
  final String courseId;
  final String publicSlug;
  @override
  State<CreatorMarketplaceCoursePage> createState()=>_CreatorMarketplaceCoursePageState();
}

class _CreatorMarketplaceCoursePageState extends State<CreatorMarketplaceCoursePage>{
  late Future<Map<String,dynamic>> _contentFuture;
  final _marketCountry = TextEditingController();
  final _marketCurrency = TextEditingController();
  Map<String,dynamic>? _marketPrice;
  bool _priceBusy = false;
  bool _checkoutBusy = false;
  String? _marketPriceMessage;

  @override
  void dispose() {
    _marketCountry.dispose();
    _marketCurrency.dispose();
    super.dispose();
  }

  Future<void> _lookupMarketPrice() async {
    final country = _marketCountry.text.trim().toUpperCase();
    final currency = _marketCurrency.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(country) ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      setState(() => _marketPriceMessage = 'أدخل رمز دولة من حرفين ورمز عملة من ثلاثة أحرف.');
      return;
    }
    setState(() { _priceBusy = true; _marketPriceMessage = null; });
    try {
      final uri = Uri.parse('$apiBaseUrl/api/v1/creator/courses/${widget.courseId}/price')
          .replace(queryParameters: {'countryCode': country, 'currencyCode': currency});
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final decoded = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code == 'published_course_price_not_found_for_market'
            ? 'لم يحدد المدرّس سعراً لهذه الدولة والعملة بعد.'
            : 'تعذر جلب سعر الدورة (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('بيانات السعر غير صحيحة.');
      if (mounted) setState(() => _marketPrice = Map<String,dynamic>.from(decoded));
    } catch (error) {
      if (mounted) setState(() {
        _marketPrice = null;
        _marketPriceMessage = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _priceBusy = false);
    }
  }

  String _returnUrl(String result) {
    final configured = paymentReturnUrl.trim();
    final base = configured.isNotEmpty ? Uri.parse(configured) : Uri.base;
    if (base.scheme != 'https' || base.host.isEmpty) {
      throw Exception('اضبط ACADEMIYAT_PAYMENT_RETURN_URL على رابط HTTPS للعودة من بوابة الدفع.');
    }
    return base.replace(queryParameters: {
      ...base.queryParameters,
      'payment_result': result,
      'course_id': widget.courseId,
    }).toString();
  }

  Future<void> _startCheckout(Map<String,dynamic> course) async {
    if (_checkoutBusy) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول أولاً لمتابعة شراء الدورة.')),
      );
      return;
    }
    final price = _marketPrice;
    if (price == null) {
      setState(() => _marketPriceMessage = 'تحقق من سعر الدورة في سوقك أولاً.');
      return;
    }
    if (_marketCountry.text.trim().toUpperCase() != price['countryCode'] ||
        _marketCurrency.text.trim().toUpperCase() != price['currencyCode']) {
      setState(() => _marketPriceMessage = 'تغيّرت الدولة أو العملة؛ أعد جلب السعر قبل الشراء.');
      return;
    }
    setState(() { _checkoutBusy = true; _marketPriceMessage = null; });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/billing/checkout'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'creatorProfileId': course['creatorProfileId'],
          'courseId': widget.courseId,
          'idempotencyKey': 'course-${widget.courseId}-${DateTime.now().microsecondsSinceEpoch}',
          'currencyCode': price['currencyCode'],
          'amountMinor': 0,
          'productType': 'course',
          'countryCode': price['countryCode'],
          'description': course['title']?.toString() ?? 'Creator course',
          'successUrl': _returnUrl('success'),
          'cancelUrl': _returnUrl('cancel'),
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء جلسة الدفع (HTTP ${response.statusCode}).');
      }
      final checkoutUrl = decoded['checkoutUrl']?.toString() ?? '';
      if (checkoutUrl.isEmpty) throw Exception('لم تُرجع بوابة الدفع رابطاً صالحاً.');
      final launched = await launchUrl(
        Uri.parse(checkoutUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) throw Exception('تعذر فتح صفحة الدفع الخارجية.');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم فتح جلسة الدفع التجريبية. لا يتم تحصيل أموال حقيقية في هذا الوضع.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _marketPriceMessage =
          error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _checkoutBusy = false);
    }
  }
  @override
  void initState(){super.initState();_contentFuture=_load();}
  Future<Map<String,dynamic>> _load() async{
    final base='$apiBaseUrl/api/v1/creator/${Uri.encodeComponent(widget.publicSlug)}/courses/${widget.courseId}';
    final token=await _tokenStorage.read(key:'access_token');
    final headers=<String,String>{if(token!=null&&token.isNotEmpty)'Authorization':'Bearer $token'};
    final courseResponse=await http.get(Uri.parse(base),headers:headers).timeout(const Duration(seconds:15));
    if(courseResponse.statusCode!=200)throw Exception('تعذر تحميل الدورة (HTTP ${courseResponse.statusCode})');
    final courseJson=jsonDecode(utf8.decode(courseResponse.bodyBytes));
    if(courseJson is! Map)throw const FormatException('بيانات الدورة غير صحيحة');
    final course=Map<String,dynamic>.from(courseJson);
    final refs=course['levelRefs'] is List?course['levelRefs'] as List:[];
    final levels=await Future.wait(refs.whereType<Map>().map((ref) async{
      final id=ref['id']?.toString()??'';
      if(id.isEmpty)return <String,dynamic>{};
      final response=await http.get(
        Uri.parse('$base/levels/${Uri.encodeComponent(id)}'), headers:headers,
      ).timeout(const Duration(seconds:15));
      if(response.statusCode==404)return <String,dynamic>{'_locked':true};
      if(response.statusCode!=200)throw Exception('تعذر تحميل أحد مستويات الدورة (HTTP ${response.statusCode})');
      final json=jsonDecode(utf8.decode(response.bodyBytes));
      if(json is! Map)throw const FormatException('بيانات المستوى غير صحيحة');
      return Map<String,dynamic>.from(json);
    }));
    final requiresEnrollment=levels.any((level)=>level['_locked']==true);
    Map<String,dynamic>? educatorProfile;
    final profileResponse=await http.get(
      Uri.parse('$apiBaseUrl/api/v1/creator/${Uri.encodeComponent(widget.publicSlug)}/educator-profile'),
    ).timeout(const Duration(seconds:15));
    if(profileResponse.statusCode==200){
      final profileJson=jsonDecode(utf8.decode(profileResponse.bodyBytes));
      if(profileJson is Map)educatorProfile=Map<String,dynamic>.from(profileJson);
    }else if(profileResponse.statusCode!=404){
      throw Exception('تعذر تحميل ملف المدرّس العام (HTTP ${profileResponse.statusCode})');
    }
    String? enrollmentId;
    if(token!=null&&token.isNotEmpty){
      try{
        final enrollmentsResponse=await http.get(
          Uri.parse('$apiBaseUrl/api/v1/learning/creator-enrollments'),
          headers:headers,
        ).timeout(const Duration(seconds:12));
        if(enrollmentsResponse.statusCode==200){
          final enrollmentJson=jsonDecode(utf8.decode(enrollmentsResponse.bodyBytes));
          if(enrollmentJson is List){
            for(final item in enrollmentJson.whereType<Map>()){
              if(item['courseId']?.toString()==widget.courseId&&item['status']=='active'){
                enrollmentId=item['enrollmentId']?.toString();
                break;
              }
            }
          }
        }
      }catch(_){
        // Course previews remain usable if the optional enrollment lookup is unavailable.
      }
    }
    return {
      'course':course,
      'enrollmentId':enrollmentId,
      'levels':levels.where((level)=>level.isNotEmpty&&level['_locked']!=true).toList(),
      'levelCount':refs.length,
      'requiresEnrollment':requiresEnrollment,
      'educatorProfile':educatorProfile,
    };
  }

  String _localized(dynamic value){
    if(value is Map){
      final preferred=value['ar']??value['en'];
      if(preferred!=null)return preferred.toString();
      for(final entry in value.values){
        if(entry!=null&&entry.toString().trim().isNotEmpty)return entry.toString();
      }
      return '';
    }
    return value?.toString()??'';
  }

  @override
  Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('معاينة الدورة')),
      body:FutureBuilder<Map<String,dynamic>>(
        future:_contentFuture,
        builder:(context,snapshot){
          if(snapshot.connectionState==ConnectionState.waiting)
            return const Center(child:CircularProgressIndicator());
          if(snapshot.hasError)
            return Center(child:Padding(
              padding:const EdgeInsets.all(24),
              child:Column(mainAxisSize:MainAxisSize.min,children:[
                const Icon(Icons.cloud_off_outlined,size:40),
                const SizedBox(height:12),
                Text(snapshot.error.toString(),textAlign:TextAlign.center),
                TextButton(onPressed:()=>setState(()=>_contentFuture=_load()),child:const Text('إعادة المحاولة')),
              ]),
            ));
          final data=snapshot.data!;
          final course=data['course'] as Map<String,dynamic>;
          final levels=data['levels'] as List<Map<String,dynamic>>;
          final courseAssessments = course['assessments'] is List
              ? (course['assessments'] as List).whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item)).toList()
              : <Map<String, dynamic>>[];
          return ListView(
            padding:const EdgeInsets.all(20),
            children:[
              Text(course['title']?.toString()??'دورة تعليمية',style:Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height:8),
              Text(course['description']?.toString()??''),
              const SizedBox(height:16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('سعر الدورة والشراء', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height:8),
                      TextField(
                        controller: _marketCountry,
                        decoration: const InputDecoration(labelText:'رمز الدولة (SY أو TR)'),
                        textCapitalization: TextCapitalization.characters,
                      ),
                      const SizedBox(height:8),
                      TextField(
                        controller: _marketCurrency,
                        decoration: const InputDecoration(labelText:'رمز العملة (SYP أو TRY أو USD)'),
                        textCapitalization: TextCapitalization.characters,
                      ),
                      const SizedBox(height:12),
                      OutlinedButton.icon(
                        onPressed: _priceBusy ? null : _lookupMarketPrice,
                        icon: _priceBusy
                            ? const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2))
                            : const Icon(Icons.currency_exchange),
                        label: const Text('عرض سعر الدورة في هذا السوق'),
                      ),
                      if (_marketPrice != null) ...[
                        const SizedBox(height:8),
                        Text('السعر: ${_marketPrice!['amountMinor']} ${_marketPrice!['currencyCode']} (بالوحدات الصغرى)'),
                        const SizedBox(height:8),
                        FilledButton.icon(
                          onPressed: _checkoutBusy ? null : () => _startCheckout(course),
                          icon: _checkoutBusy
                              ? const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2))
                              : const Icon(Icons.shopping_cart_checkout),
                          label: const Text('متابعة إلى الدفع التجريبي'),
                        ),
                      ],
                      if (_marketPriceMessage != null) ...[
                        const SizedBox(height:8),
                        Text(_marketPriceMessage!, style: TextStyle(color:Theme.of(context).colorScheme.error)),
                      ],
                      const SizedBox(height:6),
                      const Text('الدفع المتاح حالياً تجريبي فقط، ولا يتم تحصيل أموال حقيقية.'),
                    ],
                  ),
                ),
              ),
              if(data['educatorProfile'] is Map) ...[
                const SizedBox(height:16),
                Card(
                  child: Padding(
                    padding:const EdgeInsets.all(16),
                    child:Column(
                      crossAxisAlignment:CrossAxisAlignment.start,
                      children:[
                        Row(children:[
                          const Icon(Icons.person_outline),
                          const SizedBox(width:8),
                          Text('عن المدرّس',style:Theme.of(context).textTheme.titleMedium),
                        ]),
                        const SizedBox(height:8),
                        Text((data['educatorProfile'] as Map)['displayName']?.toString()??'مدرّس مستقل',
                          style:Theme.of(context).textTheme.titleLarge),
                        if(((data['educatorProfile'] as Map)['biography']?.toString()??'').trim().isNotEmpty)
                          Padding(
                            padding:const EdgeInsets.only(top:6),
                            child:Text((data['educatorProfile'] as Map)['biography'].toString()),
                          ),
                        const SizedBox(height:8),
                        Text('الخبرة: ${(data['educatorProfile'] as Map)['experienceYears']??'—'} سنة'),
                        Text('اللغات: ${((data['educatorProfile'] as Map)['languages'] as List? ?? const []).join('، ')}'),
                        Text('مجالات التدريس: ${((data['educatorProfile'] as Map)['categories'] as List? ?? const []).join('، ')}'),
                        const SizedBox(height:12),
                        OutlinedButton.icon(
                          onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(
                            builder:(_)=>CreatorPublicProfilePage(publicSlug:widget.publicSlug),
                          )),
                          icon:const Icon(Icons.school_outlined),
                          label:const Text('عرض جميع دورات المدرّس'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height:8),
              Text('اللغة: ${course['languageCode']??'—'} • المستويات: ${data['levelCount']??levels.length}'),
              if(data['requiresEnrollment']==true)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('هذه الدورة تتطلب اشتراكاً للوصول إلى مستوياتها. سجّل الدخول، تحقق من سعرها في سوقك، ثم أكمل الدفع التجريبي.'),
                  ),
                ),
              if (courseAssessments.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('اختبارات الدورة', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                for (final assessment in courseAssessments)
                  CreatorMarketplaceAssessmentCard(
                    assessment: assessment,
                    courseId: widget.courseId,
                    publicSlug: widget.publicSlug,
                    enrollmentId: data['enrollmentId']?.toString(),
                  ),
              ],
              const Divider(height:28),
              Text('محتوى الدورة',style:Theme.of(context).textTheme.titleLarge),
              if(levels.isEmpty)const Text('لا توجد مستويات منشورة حالياً.'),
              ...levels.map((level){
                final units=level['units'] is List?level['units'] as List:[];
                return Card(child:ExpansionTile(
                  title:Text(_localized(level['title']).isEmpty?'مستوى تعليمي':_localized(level['title'])),
                  subtitle:Text('الوحدات: ${units.length}'),
                  children:units.whereType<Map>().map((unit){
                    final lessons=unit['lessons'] is List?unit['lessons'] as List:[];
                    return ExpansionTile(
                      title:Text(_localized(unit['title']).isEmpty?'وحدة تعليمية':_localized(unit['title'])),
                      subtitle:Text('الدروس: ${lessons.length}'),
                      children:lessons.whereType<Map>().map((lesson) {
                        final lessonItems = lessons.whereType<Map>()
                            .map((item) => Map<String, dynamic>.from(item)).toList();
                        final lessonIndex = lessonItems.indexWhere(
                            (item) => item['id']?.toString() == lesson['id']?.toString());
                        final blocks = ((lesson['content'] as Map?)?['blocks'] as List? ?? const []);
                        return ListTile(
                          leading: const Icon(Icons.play_lesson_outlined),
                          title: Text(_localized(lesson['title']).isEmpty
                              ? 'درس' : _localized(lesson['title'])),
                          subtitle: Text(
                            '${_localized(lesson['description'])}'
                            '${blocks.isEmpty ? ' • لا يوجد محتوى' : ' • ${blocks.length} عناصر تعليمية'}',
                          ),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () {
                            Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CreatorMarketplaceLessonPage(
                                courseTitle: course['title']?.toString() ?? 'دورة تعليمية',
                                levelTitle: _localized(level['title']),
                                unitTitle: _localized(unit['title']),
                                lessons: lessonItems,
                                initialIndex: lessonIndex < 0 ? 0 : lessonIndex,
                                enrollmentId: data['enrollmentId']?.toString(),
                              ),
                            ));
                          },
                        );
                      }).toList(),
                    );
                  }).toList(),
                ));
              }),
            ],
          );
        },
      ),
    ),
  );
}

class CreatorMarketplaceLessonPage extends StatefulWidget {
  const CreatorMarketplaceLessonPage({
    super.key,
    required this.courseTitle,
    required this.levelTitle,
    required this.unitTitle,
    required this.lessons,
    required this.initialIndex,
    this.enrollmentId,
  });

  final String? enrollmentId;
  final String courseTitle;
  final String levelTitle;
  final String unitTitle;
  final List<Map<String, dynamic>> lessons;
  final int initialIndex;

  @override
  State<CreatorMarketplaceLessonPage> createState() =>
      _CreatorMarketplaceLessonPageState();
}

class _CreatorMarketplaceLessonPageState
    extends State<CreatorMarketplaceLessonPage> {
  late int _index;
  final Set<String> _completedLessonIds = {};
  bool _progressLoading = false;
  bool _completing = false;
  String? _progressMessage;

  @override
  void initState() {
    super.initState();
    _index = widget.lessons.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.lessons.length - 1).toInt();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null || enrollmentId.isEmpty) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return;
    if (mounted) setState(() => _progressLoading = true);
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/creator-enrollments/$enrollmentId/progress'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل تقدمك (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('بيانات التقدم غير صحيحة.');
      final currentVersions = <String, int>{
        for (final lesson in widget.lessons)
          if (lesson['id'] != null)
            lesson['id'].toString():
                (lesson['contentVersion'] as num?)?.toInt() ?? 1,
      };
      final completed = decoded.whereType<Map>().where((item) {
        final id = item['lessonId']?.toString() ?? '';
        final version = (item['contentVersion'] as num?)?.toInt() ?? 1;
        return id.isNotEmpty && currentVersions[id] == version;
      }).map((item) => item['lessonId'].toString()).toSet();
      if (mounted) setState(() {
        _completedLessonIds
          ..clear()
          ..addAll(completed);
        _progressMessage = null;
      });
    } catch (error) {
      if (mounted) setState(() =>
          _progressMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _progressLoading = false);
    }
  }

  Future<void> _completeCurrentLesson() async {
    final enrollmentId = widget.enrollmentId;
    final lessonId = widget.lessons.isEmpty
        ? '' : widget.lessons[_index]['id']?.toString() ?? '';
    if (enrollmentId == null || enrollmentId.isEmpty || lessonId.isEmpty) {
      setState(() => _progressMessage = 'حفظ التقدم متاح بعد التسجيل في الدورة.');
      return;
    }
    if (_completedLessonIds.contains(lessonId) || _completing) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) setState(() => _progressMessage = 'انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      return;
    }
    setState(() { _completing = true; _progressMessage = null; });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/creator-enrollments/$enrollmentId/lessons/${Uri.encodeComponent(lessonId)}/complete'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final decoded = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = decoded is Map ? decoded['code']?.toString() ?? decoded['title']?.toString() : null;
        throw Exception(code == 'published_lesson_or_active_enrollment_not_found'
            ? 'لم يعد هذا الدرس منشوراً أو أن تسجيلك غير نشط.'
            : 'تعذر حفظ إكمال الدرس (HTTP ${response.statusCode}).');
      }
      if (mounted) setState(() {
        _completedLessonIds.add(lessonId);
        _progressMessage = 'تم حفظ إكمال الدرس في حسابك.';
      });
    } catch (error) {
      if (mounted) setState(() =>
          _progressMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _completing = false);
    }
  }

  String _localized(dynamic value) {
    if (value is Map) {
      final arabic = value['ar']?.toString().trim() ?? '';
      final english = value['en']?.toString().trim() ?? '';
      return arabic.isNotEmpty ? arabic : english;
    }
    return value?.toString() ?? '';
  }

  void _move(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.lessons.length) return;
    setState(() => _index = next);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lessons.isEmpty) {
      return const Scaffold(body: Center(child: Text('لا يوجد درس لعرضه.')));
    }
    final lesson = widget.lessons[_index];
    final title = _localized(lesson['title']).isEmpty
        ? 'درس تعليمي' : _localized(lesson['title']);
    final content = lesson['content'] is Map
        ? lesson['content'] as Map : const {};
    final blocks = content['blocks'] is List
        ? (content['blocks'] as List).whereType<Map>().toList()
        : const <Map>[];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(widget.courseTitle,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('${widget.levelTitle} • ${widget.unitTitle}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: (_index + 1) / widget.lessons.length),
            const SizedBox(height: 6),
            Text('الدرس ${_index + 1} من ${widget.lessons.length}',
                style: Theme.of(context).textTheme.labelMedium),
            if (_progressLoading) const LinearProgressIndicator(),
            if (widget.enrollmentId == null)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('أنت تشاهد معاينة الدرس. يتاح حفظ تقدم التعلم بعد التسجيل في الدورة.'),
                ),
              ),
            if (widget.enrollmentId != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    _completedLessonIds.contains(lesson['id']?.toString())
                        ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: _completedLessonIds.contains(lesson['id']?.toString())
                        ? Theme.of(context).colorScheme.primary : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    _completedLessonIds.contains(lesson['id']?.toString())
                        ? 'تم إكمال هذا الدرس وحفظ تقدمك.'
                        : 'لم يتم تسجيل إكمال هذا الدرس بعد.',
                  )),
                ],
              ),
            ],
            if (_progressMessage != null) ...[
              const SizedBox(height: 8),
              Text(_progressMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 20),
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            if (_localized(lesson['description']).trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_localized(lesson['description'])),
            ],
            const SizedBox(height: 20),
            if (blocks.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('لم يضف المدرّس محتوى لهذا الدرس بعد.'),
                ),
              ),
            for (var i = 0; i < blocks.length; i++)
              _buildBlock(context, blocks[i], i),
            const SizedBox(height: 24),
            if (widget.enrollmentId != null)
              FilledButton.icon(
                onPressed: _completing || _completedLessonIds.contains(lesson['id']?.toString())
                    ? null : _completeCurrentLesson,
                icon: _completing
                    ? const SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.task_alt),
                label: Text(_completedLessonIds.contains(lesson['id']?.toString())
                    ? 'تم إكمال الدرس' : 'تحديد الدرس كمكتمل'),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _index > 0 ? () => _move(-1) : null,
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('الدرس السابق'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _index + 1 < widget.lessons.length
                        ? () => _move(1) : null,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('الدرس التالي'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlock(BuildContext context, Map block, int index) {
    final type = block['type']?.toString() ?? 'text';
    if (type == 'code') {
      final code = block['code']?.toString() ?? '';
      return Card(
        key: ValueKey('lesson-code-$index'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                Icon(Icons.code),
                SizedBox(width: 8),
                Text('مثال برمجي'),
              ]),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  code,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final localized = block['text'];
    final text = _localized(localized);
    final heading = switch (type) {
      'heading' => true,
      'quote' => false,
      _ => false,
    };
    return Card(
      key: ValueKey('lesson-block-$index'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: type == 'quote'
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.format_quote),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text,
                      style: Theme.of(context).textTheme.bodyLarge)),
                ],
              )
            : Text(text,
                style: heading
                    ? Theme.of(context).textTheme.titleLarge
                    : Theme.of(context).textTheme.bodyLarge),
      ),
    );
  }
}

class CreatorMarketplaceAssessmentCard extends StatefulWidget {
  const CreatorMarketplaceAssessmentCard({
    super.key,
    required this.assessment,
    required this.courseId,
    required this.publicSlug,
    required this.enrollmentId,
  });

  final Map<String, dynamic> assessment;
  final String courseId;
  final String publicSlug;
  final String? enrollmentId;

  @override
  State<CreatorMarketplaceAssessmentCard> createState() =>
      _CreatorMarketplaceAssessmentCardState();
}

class _CreatorMarketplaceAssessmentCardState
    extends State<CreatorMarketplaceAssessmentCard> {
  final Map<String, Set<String>> _selected = {};
  final Map<String, TextEditingController> _shortAnswers = {};
  bool _busy = false;
  bool _loadingAttempts = false;
  String? _error;
  String? _attemptHistoryError;
  Map<String, dynamic>? _result;
  List<Map<String, dynamic>> _attempts = [];

  List<Map<String, dynamic>> get _questions =>
      (widget.assessment['questions'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

  @override
  void initState() {
    super.initState();
    for (final question in _questions) {
      final id = question['id']?.toString() ?? '';
      if (question['type'] == 'short_answer' && id.isNotEmpty) {
        _shortAnswers[id] = TextEditingController();
      }
    }
    _loadAttempts();
  }

  Future<void> _loadAttempts() async {
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null || enrollmentId.isEmpty) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted || token == null || token.isEmpty) return;
    setState(() { _loadingAttempts = true; _attemptHistoryError = null; });
    try {
      final assessmentId = widget.assessment['id']?.toString() ?? '';
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/creator/${Uri.encodeComponent(widget.publicSlug)}/courses/${widget.courseId}/assessments/${Uri.encodeComponent(assessmentId)}/attempts',
      ).replace(queryParameters: {'enrollmentId': enrollmentId});
      final response = await http.get(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل محاولاتك السابقة (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('سجل المحاولات غير صحيح.');
      if (mounted) setState(() {
        _attempts = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
      });
    } catch (error) {
      if (mounted) setState(() => _attemptHistoryError =
          error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loadingAttempts = false);
    }
  }

  @override
  void dispose() {
    for (final controller in _shortAnswers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _localized(dynamic value) {
    if (value is Map) {
      final arabic = value['ar']?.toString().trim() ?? '';
      final english = value['en']?.toString().trim() ?? '';
      return arabic.isNotEmpty ? arabic : english;
    }
    return value?.toString() ?? '';
  }

  Future<void> _submit() async {
    if (_busy) return;
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null || enrollmentId.isEmpty) {
      setState(() => _error = 'يجب التسجيل في الدورة قبل تقديم الاختبار.');
      return;
    }
    final answers = <String, List<String>>{};
    for (final question in _questions) {
      final id = question['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      if (question['type'] == 'short_answer') {
        final value = _shortAnswers[id]?.text.trim() ?? '';
        if (value.isEmpty) {
          setState(() => _error = 'أجب عن جميع الأسئلة قبل الإرسال.');
          return;
        }
        answers[id] = [value];
      } else {
        final selected = _selected[id] ?? <String>{};
        if (selected.isEmpty) {
          setState(() => _error = 'أجب عن جميع الأسئلة قبل الإرسال.');
          return;
        }
        answers[id] = selected.toList();
      }
    }
    if (answers.length != _questions.length || answers.isEmpty) {
      setState(() => _error = 'لا يحتوي الاختبار على أسئلة صالحة.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      setState(() => _error = 'انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      return;
    }
    final assessmentId = widget.assessment['id']?.toString() ?? '';
    if (assessmentId.isEmpty) {
      setState(() => _error = 'معرّف الاختبار غير صالح.');
      return;
    }
    setState(() { _busy = true; _error = null; _result = null; });
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/creator/${Uri.encodeComponent(widget.publicSlug)}/courses/${widget.courseId}/assessments/${Uri.encodeComponent(assessmentId)}/attempts',
      ).replace(queryParameters: {'enrollmentId': enrollmentId});
      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'answers': answers}),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.body.isEmpty
          ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'active_enrollment_not_found' => 'تسجيلك في هذه الدورة غير نشط.',
          'published_course_not_found' => 'الدورة لم تعد منشورة أو متاحة.',
          'course_not_published' => 'الدورة لم تعد منشورة أو متاحة.',
          'assessment_not_found' => 'الاختبار لم يعد منشوراً.',
          'assessment_not_published' => 'الاختبار لم يعد منشوراً.',
          'invalid_answers' => 'الإجابات المرسلة غير صالحة.',
          _ => 'تعذر تصحيح الاختبار (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (mounted) setState(() => _result = Map<String, dynamic>.from(decoded));
      await _loadAttempts();
    } catch (error) {
      if (mounted) setState(() =>
          _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _localized(widget.assessment['title']).isEmpty
        ? 'اختبار الدورة' : _localized(widget.assessment['title']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.quiz_outlined),
              const SizedBox(width: 8),
              Expanded(child: Text(title,
                  style: Theme.of(context).textTheme.titleMedium)),
            ]),
            const SizedBox(height: 8),
            Text('عدد الأسئلة: ${_questions.length} • علامة النجاح: ${widget.assessment['passThresholdPercent'] ?? 70}%'),
            const Divider(height: 20),
            for (var index = 0; index < _questions.length; index++)
              _buildQuestion(context, _questions[index], index),
            if (widget.enrollmentId == null)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('يتاح تقديم الاختبار وحفظ نتيجته بعد التسجيل في الدورة.'),
              )
            else
              FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
                label: const Text('إرسال الإجابات وتصحيح الاختبار'),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(
                  color: Theme.of(context).colorScheme.error)),
            ],
            if (_loadingAttempts) const LinearProgressIndicator(),
            if (_attemptHistoryError != null)
              Text(_attemptHistoryError!, style: TextStyle(
                  color: Theme.of(context).colorScheme.error)),
            if (_attempts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('محاولاتك السابقة',
                  style: Theme.of(context).textTheme.titleSmall),
              for (final attempt in _attempts.take(5))
                ListTile(
                  dense: true,
                  leading: Icon(attempt['passed'] == true
                      ? Icons.check_circle_outline : Icons.assignment_outlined),
                  title: Text('النتيجة: ${attempt['score']} / ${attempt['maxScore']}'),
                  subtitle: Text(
                    '${attempt['passed'] == true ? 'ناجح' : 'لم ينجح'} • '
                    '${DateTime.tryParse(attempt['submittedAt']?.toString() ?? '')?.toLocal().toString().split('.').first ?? ''}',
                  ),
                ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Icon(_result!['passed'] == true
                        ? Icons.verified_outlined : Icons.info_outline),
                    const SizedBox(width: 10),
                    Expanded(child: Text(
                      'النتيجة: ${_result!['score']} / ${_result!['maxScore']} • '
                      '${_result!['passed'] == true ? 'ناجح' : 'لم تحقق درجة النجاح'}',
                    )),
                  ]),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuestion(BuildContext context,
      Map<String, dynamic> question, int index) {
    final id = question['id']?.toString() ?? '';
    final type = question['type']?.toString() ?? 'single_choice';
    final options = (question['options'] as List? ?? const [])
        .whereType<Map>().toList();
    final prompt = _localized(question['prompt']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${index + 1}. $prompt',
              style: Theme.of(context).textTheme.titleSmall),
          if (type == 'short_answer')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(
                controller: _shortAnswers[id],
                maxLength: 2048,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'إجابتك',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _result = null),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: options.map((option) {
                  final optionId = option['id']?.toString() ?? '';
                  final label = _localized(option['text']);
                  final selected = (_selected[id] ?? <String>{})
                      .contains(optionId);
                  return type == 'multiple_choice'
                      ? FilterChip(
                          label: Text(label),
                          selected: selected,
                          onSelected: (value) => setState(() {
                            final values = _selected.putIfAbsent(id, () => <String>{});
                            if (value) {
                              values.add(optionId);
                            } else {
                              values.remove(optionId);
                            }
                            _result = null;
                          }),
                        )
                      : ChoiceChip(
                          label: Text(label),
                          selected: selected,
                          onSelected: (_) => setState(() {
                            _selected[id] = {optionId};
                            _result = null;
                          }),
                        );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 30),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
              ],
            ),
            const SizedBox(height: 10),
            SelectableText(message),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class _Navigation extends StatelessWidget {
  const _Navigation({required this.selectedIndex, required this.onSelected});

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('الأكاديميات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ),
        for (var i = 0; i < _AcademiyatHomePageState._sections.length; i++)
          ListTile(
            selected: selectedIndex == i,
            leading: Icon(_AcademiyatHomePageState._sections[i].icon),
            title: Text(_AcademiyatHomePageState._sections[i].title),
            onTap: () => onSelected(i),
          ),
      ],
    );
  }
}

String? _localizedText(Object? value) {
  if (value is Map) {
    final map = Map<String, dynamic>.from(value);
    return map['ar'] as String? ?? map['en'] as String?;
  }
  return value?.toString();
}

String _allLocalizedText(Object? value) {
  if (value is Map) {
    return value.values.whereType<String>().join(' ');
  }
  return value?.toString() ?? '';
}

class CreatorMarketplaceEnrollmentsPage extends StatefulWidget {
  const CreatorMarketplaceEnrollmentsPage({super.key});

  @override
  State<CreatorMarketplaceEnrollmentsPage> createState() =>
      _CreatorMarketplaceEnrollmentsPageState();
}

class _CreatorMarketplaceEnrollmentsPageState
    extends State<CreatorMarketplaceEnrollmentsPage> {
  late Future<List<Map<String, dynamic>>> _enrollmentsFuture;

  @override
  void initState() {
    super.initState();
    _enrollmentsFuture = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول لعرض الدورات التي التحقت بها.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/creator-enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('استجابة التسجيلات غير صحيحة.');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('دوراتي المسجلة'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => setState(() => _enrollmentsFuture = _load()),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _enrollmentsFuture,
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
                    const Icon(Icons.lock_outline, size: 40),
                    const SizedBox(height: 12),
                    Text(snapshot.error.toString(), textAlign: TextAlign.center),
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                      ),
                      child: const Text('تسجيل الدخول'),
                    ),
                  ],
                ),
              ),
            );
          }
          final enrollments = snapshot.data ?? const [];
          if (enrollments.isEmpty) {
            return const Center(child: Text('لم تلتحق بأي دورة من دورات المدرّسين المستقلين بعد.'));
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final item in enrollments)
                Builder(builder: (context) {
                  final tracked = (item['trackedLessons'] as num?)?.toInt() ?? 0;
                  final completed = (item['completedLessons'] as num?)?.toInt() ?? 0;
                  final progress = enrollmentProgressPercent(item);
                  final isActive = item['status'] == 'active';
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          ListTile(
                            leading: Icon(isActive
                                ? Icons.menu_book_outlined
                                : Icons.lock_outline),
                            title: Text(item['title']?.toString() ?? 'دورة تعليمية'),
                            subtitle: Text(
                              'المدرّس: ${item['creatorDisplayName'] ?? '—'} • الحالة: ${item['status'] ?? '—'}',
                            ),
                            trailing: Icon(isActive
                                ? Icons.chevron_left
                                : Icons.lock_outline),
                            enabled: isActive,
                            onTap: !isActive
                                ? null
                                : () {
                                    final courseId = item['courseId']?.toString() ?? '';
                                    final slug = item['publicSlug']?.toString() ?? '';
                                    if (courseId.isEmpty || slug.isEmpty) return;
                                    Navigator.of(context).push(MaterialPageRoute<void>(
                                      builder: (_) => CreatorMarketplaceCoursePage(
                                        courseId: courseId,
                                        publicSlug: slug,
                                      ),
                                    ));
                                  },
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: tracked == 0
                                ? const Align(
                                    alignment: Alignment.centerRight,
                                    child: Text('لا توجد دروس منشورة لاحتساب التقدم بعد.'),
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text('تقدمك في الدورة'),
                                          Text(
                                            '${progress.toStringAsFixed(0)}% • ${completed.clamp(0, tracked)} من $tracked درس',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      LinearProgressIndicator(value: progress / 100),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    ),
  );
}

List<Map<String, dynamic>> filterCourseCatalogue(
  Iterable<Map<String, dynamic>> courses, {
  String? stage,
  String? academyId,
  String query = '',
}) {
  final normalizedQuery = query.trim().toLowerCase();
  return courses.where((course) {
    if (stage != null && course['stage'] != stage) return false;
    if (academyId != null && course['academyId'] != academyId) return false;
    if (normalizedQuery.isEmpty) return true;
    final searchable = <String>[
      _allLocalizedText(course['title']),
      _allLocalizedText(course['description']),
      course['id']?.toString() ?? '',
      course['academyId']?.toString() ?? '',
    ].join(' ').toLowerCase();
    return searchable.contains(normalizedQuery);
  }).toList();
}

List<Map<String, dynamic>> filterInstructorAssignments(
  Iterable<Map<String, dynamic>> instructors, {
  String query = '',
  String? membershipStatus,
  String sort = 'email',
}) {
  final normalizedQuery = query.trim().toLowerCase();
  final filtered = instructors.where((instructor) {
    final email = (instructor['email'] ?? '').toString().toLowerCase();
    final status = (instructor['membershipStatus'] ?? '').toString();
    return (normalizedQuery.isEmpty || email.contains(normalizedQuery)) &&
        (membershipStatus == null || status == membershipStatus);
  }).toList();
  filtered.sort((a, b) {
    if (sort == 'assignments') {
      final aCount = ((a['assignedCourseIds'] as List?) ?? const []).length;
      final bCount = ((b['assignedCourseIds'] as List?) ?? const []).length;
      final byCount = bCount.compareTo(aCount);
      if (byCount != 0) return byCount;
    } else if (sort == 'status') {
      final byStatus = (a['membershipStatus'] ?? '').toString()
          .compareTo((b['membershipStatus'] ?? '').toString());
      if (byStatus != 0) return byStatus;
    }
    return (a['email'] ?? '').toString().toLowerCase()
        .compareTo((b['email'] ?? '').toString().toLowerCase());
  });
  return filtered;
}

Future<Map<String, dynamic>> _loadDocument(String path) async {
  final response = await http.get(Uri.parse('$apiBaseUrl$path'))
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) {
    throw Exception('تعذر تحميل المحتوى (HTTP ${response.statusCode})');
  }
  final decoded = jsonDecode(utf8.decode(response.bodyBytes));
  if (decoded is! Map) throw const FormatException('صيغة المستند غير صحيحة');
  return Map<String, dynamic>.from(decoded);
}

class CourseDetailPage extends StatefulWidget {
  const CourseDetailPage({
    required this.academyId,
    required this.courseId,
    super.key,
  });

  final String academyId;
  final String courseId;

  @override
  State<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends State<CourseDetailPage> {
  late Future<Map<String, dynamic>> _course;
  bool _canViewPrivate = false;
  bool _canEditCourse = false;
  String? _courseEditorMessage;
  late Future<List<Map<String, dynamic>>> _assignedInstructors;
  late Future<List<Map<String, dynamic>>> _instructorLearners;
  bool _isAssignedInstructor = false;
  final _learnerSearchController = TextEditingController();
  String _learnerStatusFilter = 'all';
  String _learnerCertificateFilter = 'all';
  String _learnerProgressFilter = 'all';
  String _learnerSortOrder = 'recent';
  final _instructorEmail = TextEditingController();
  String? _enrollmentId;
  bool _enrolling = false;
  String? _enrollmentMessage;

  @override
  void initState() {
    super.initState();
    _course = _loadDocument('/api/v1/academies/${widget.academyId}/courses/${widget.courseId}');
    _assignedInstructors = Future.value(<Map<String, dynamic>>[]);
    _instructorLearners = Future.value(<Map<String, dynamic>>[]);
    _loadEnrollment();
    _checkAdminRole();
  }

  Future<List<Map<String, dynamic>>> _loadInstructorLearners() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/instructor/academies/${widget.academyId}/courses/${widget.courseId}/learners'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      final code = decoded is Map ? decoded['code']?.toString() : null;
      throw Exception(code ?? 'تعذر تحميل طلاب الدورة (HTTP ${response.statusCode})');
    }
    return (decoded as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _copyLearnerProgressCsv(List<Map<String, dynamic>> learners) async {
    String cell(dynamic raw) {
      var value = raw?.toString() ?? '';
      if (value.isNotEmpty && ' =+-@\\t\\r'.contains(value[0])) {
        value = "'$value";
      }
      return '"${value.replaceAll('"', '""')}"';
    }

    const headers = [
      'enrollment_id', 'student_email', 'enrollment_status', 'enrolled_at',
      'tracked_lessons', 'completed_lessons', 'average_progress_percent',
      'last_activity_at', 'assessment_attempts', 'average_assessment_score',
      'certificate_issued',
    ];
    final rows = <String>[headers.map(cell).join(',')];
    for (final learner in learners) {
      rows.add([
        learner['enrollmentId'],
        learner['email'],
        learner['enrollmentStatus'],
        learner['enrolledAt'],
        learner['trackedLessons'],
        learner['completedLessons'],
        learner['averageProgressPercent'],
        learner['lastActivityAt'],
        learner['assessmentAttempts'],
        learner['averageAssessmentScore'],
        learner['hasIssuedCertificate'] == true ? 'true' : 'false',
      ].map(cell).join(','));
    }
    final csv = '\uFEFF${rows.join('\r\n')}';
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم نسخ كشف تقدم ${learners.length} طالباً إلى الحافظة (CSV)')),
    );
  }

  Future<void> _showLearnerAssessmentAttempts(String enrollmentId) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول مجدداً.')),
      );
      return;
    }
    var loadingDialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/instructor/academies/${widget.academyId}/courses/${widget.courseId}/learners/$enrollmentId/assessment-attempts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      loadingDialogOpen = false;
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] : 'تعذر تحميل نتائج الاختبارات');
      }
      final attempts = decoded is List ? decoded.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList() : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تفاصيل نتائج اختبارات الطالب'),
            content: SizedBox(
              width: 560,
              child: attempts.isEmpty
                  ? const Text('لم يقدّم الطالب أي اختبار بعد.')
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: attempts.length,
                      separatorBuilder: (_, __) => const Divider(),
                      itemBuilder: (context, index) {
                        final attempt = attempts[index];
                        return ListTile(
                          leading: Icon(attempt['passed'] == true
                              ? Icons.verified_outlined : Icons.assignment_outlined),
                          title: Text(attempt['assessmentId']?.toString() ?? 'اختبار'),
                          subtitle: Text(
                            'الدرجة: ${attempt['score'] ?? '—'} / ${attempt['maxScore'] ?? '—'}'
                            ' • إصدار ${attempt['assessmentVersion'] ?? '—'}',
                          ),
                          trailing: Text(attempt['passed'] == true ? 'ناجح' : 'لم يجتز'),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        if (loadingDialogOpen) Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _checkAdminRole() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200 && mounted) {
        final profile = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
        final memberships = (profile['memberships'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        final matchingMemberships = memberships.where((item) =>
            item['academyId'] == widget.academyId
            && item['status'] == 'active'
            && (item['role'] == 'academy_admin' || item['role'] == 'instructor')).toList();
        final membership = matchingMemberships.isEmpty
            ? null
            : matchingMemberships.firstWhere(
                (item) => item['role'] == 'academy_admin',
                orElse: () => matchingMemberships.first,
              );
        final superAdmin = profile['role'] == 'super_admin';
        if (superAdmin || membership != null) {
          final adminResponse = await http.get(
            Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (adminResponse.statusCode == 200 && mounted) {
            setState(() {
              _canViewPrivate = true;
              _canEditCourse = superAdmin || membership?['role'] == 'academy_admin';
              _isAssignedInstructor = !superAdmin && membership?['role'] == 'instructor';
              if (_canEditCourse) _assignedInstructors = _loadAssignedInstructors();
              if (_isAssignedInstructor) _instructorLearners = _loadInstructorLearners();
              _course = Future.value(Map<String, dynamic>.from(jsonDecode(adminResponse.body) as Map));
            });
          }
        }
      }
    } catch (_) {}
  }


  Future<void> _addLevel(Map<String, dynamic> course) async {
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة مستوى جديد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف المستوى')),
              TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'اسم المستوى بالعربية')),
              TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'اسم المستوى بالإنجليزية')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إنشاء المستوى')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      id.dispose(); titleAr.dispose(); titleEn.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      id.dispose(); titleAr.dispose(); titleEn.dispose();
      return;
    }
    try {
      final levelId = id.text.trim();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'expectedCourseVersion': course['contentVersion'],
          'level': {
            'schemaVersion': '1.0.0',
            'documentType': 'level',
            'id': levelId,
            'courseId': widget.courseId,
            'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
            'description': {'ar': '', 'en': ''},
            'units': [
              {
                'id': '${levelId}-unit-01',
                'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
                'order': 1000,
                'lessons': [],
              }
            ],
            'assessments': [],
            'liveSessions': [],
            'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
          },
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إنشاء المستوى');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode == 200 && mounted) {
        setState(() {
          _course = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
          _courseEditorMessage = 'تم إنشاء المستوى وإضافته إلى الدورة';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      id.dispose(); titleAr.dispose(); titleEn.dispose();
    }
  }

  Future<void> _editCourse(Map<String, dynamic> course) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(course),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير الدورة وإعدادات النشر'),
          content: SizedBox(
            width: 680,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'يمكن تعديل الوصف والمستويات والاختبارات وإعدادات النشر وحالة المراجعة.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الدورة')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final document = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير.');
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': course['contentVersion'], 'document': document}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ الدورة');
      }
      if (mounted) setState(() {
        _course = Future.value(Map<String, dynamic>.from(body as Map));
        _courseEditorMessage = 'تم حفظ الدورة وتحديث فهرسها';
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _loadEnrollment() async {
    final saved = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (mounted && saved != null) setState(() => _enrollmentId = saved);
  }

  Future<void> _enroll() async {
    if (_enrolling || _enrollmentId != null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const AuthPage(),
      ));
      return;
    }
    setState(() {
      _enrolling = true;
      _enrollmentMessage = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
        }),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر الالتحاق بالدورة');
      }
      final id = (body as Map)['enrollmentId'].toString();
      await _tokenStorage.write(
        key: 'enrollment:${widget.academyId}:${widget.courseId}',
        value: id,
      );
      if (mounted) setState(() {
        _enrollmentId = id;
        _enrollmentMessage = 'أصبحت مسجلاً في هذه الدورة';
      });
    } catch (error) {
      if (mounted) setState(() => _enrollmentMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _enrolling = false);
    }
  }

  @override
  void dispose() {
    _learnerSearchController.dispose();
    _instructorEmail.dispose();
    super.dispose();
  }


  Future<void> _uploadCourseMedia(Map<String, dynamic> course, String kind) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'video'
          ? ['mp4', 'webm']
          : kind == 'image'
              ? ['jpg', 'jpeg', 'png', 'webp']
              : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : extension == 'jpg' || extension == 'jpeg'
                    ? 'image/jpeg'
                    : extension == 'png'
                        ? 'image/png'
                        : extension == 'webp'
                            ? 'image/webp'
                            : null;
    if (contentType == null) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    final stream = file.readStream ??
        (file.bytes == null ? null : Stream<List<int>>.value(file.bytes!));
    if (stream == null) {
      setState(() => _courseEditorMessage = 'تعذر قراءة الملف من الجهاز.');
      return;
    }
    setState(() => _courseEditorMessage = 'جارٍ رفع الملف...');
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/media'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['kind'] = kind;
      request.fields['expectedVersion'] = course['contentVersion'].toString();
      request.files.add(http.MultipartFile(
        'file', stream, file.size,
        filename: file.name,
        contentType: MediaType.parse(contentType),
      ));
      final sent = await request.send().timeout(const Duration(minutes: 20));
      final response = await http.Response.fromStream(sent);
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث الدورة.');
      if (mounted) setState(() {
        _course = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _courseEditorMessage = kind == 'video' ? 'تم رفع فيديو الدورة' : 'تم رفع PDF الدورة';
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }


  Future<void> _unassignInstructor([String? selectedEmail]) async {
    final email = (selectedEmail ?? _instructorEmail.text).trim();
    if (email.isEmpty) {
      setState(() => _courseEditorMessage = 'أدخل بريد المدرب لإلغاء إسناده');
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد إلغاء الإسناد'),
          content: Text('هل تريد إزالة المدرب $email من هذه الدورة؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تأكيد الإزالة')),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.delete(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/instructors/${Uri.encodeComponent(email)}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إلغاء إسناد المدرب');
      }
      if (mounted) setState(() {
        _courseEditorMessage = body is Map && body['status'] == 'already_unassigned'
            ? 'المدرب غير مسند إلى هذه الدورة حالياً؛ لم يتغير شيء.'
            : 'تم إلغاء إسناد المدرب من الدورة';
        _assignedInstructors = _loadAssignedInstructors();
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<List<Map<String, dynamic>>> _loadAssignedInstructors() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/instructors'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل قائمة المدربين');
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _assignInstructor() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/instructors'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'email': _instructorEmail.text.trim()}),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إسناد المدرب');
      if (mounted) setState(() {
        _courseEditorMessage = body is Map && body['status'] == 'already_assigned'
            ? 'المدرب مسند إلى هذه الدورة مسبقاً؛ لم يتم تغيير تاريخ الإسناد.'
            : 'تم إسناد المدرب إلى الدورة';
        _assignedInstructors = _loadAssignedInstructors();
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _openCourseMedia(String assetId, String kind) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول للوصول إلى ملفات الدورة')),
      );
      return;
    }
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/media/$assetId/access'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر فتح الوسائط');
      }
      final streamUrl = (body as Map)['streamUrl'].toString();
      if (kind == 'image') {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => Dialog(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: InteractiveViewer(
                child: Image.network(
                  streamUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('تعذر تحميل الصورة التعليمية'),
                  ),
                ),
              ),
            ),
          ),
        );
      } else if (kind == 'video') {
        if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VideoPlayerPage(title: 'فيديو الدورة', streamUrl: streamUrl),
        ));
      } else {
        final opened = await launchUrl(Uri.parse(streamUrl), mode: LaunchMode.externalApplication);
        if (!opened && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذر فتح ملف PDF')),
          );
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _uploadCourseMedia(Map<String, dynamic> course, String kind) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'video'
          ? ['mp4', 'webm']
          : kind == 'image'
              ? ['jpg', 'jpeg', 'png', 'webp']
              : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : extension == 'jpg' || extension == 'jpeg'
                    ? 'image/jpeg'
                    : extension == 'png'
                        ? 'image/png'
                        : extension == 'webp'
                            ? 'image/webp'
                            : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))
        || (kind == 'image' && !['jpg', 'jpeg', 'png', 'webp'].contains(extension))) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      setState(() => _courseEditorMessage = 'انتهت جلسة الدخول.');
      return;
    }
    final stream = file.readStream ??
        (file.bytes == null ? null : Stream<List<int>>.value(file.bytes!));
    if (stream == null) {
      setState(() => _courseEditorMessage = 'تعذر قراءة الملف من الجهاز.');
      return;
    }
    setState(() => _courseEditorMessage = 'جارٍ رفع ملف الدورة...');
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/media'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['kind'] = kind;
      request.fields['expectedVersion'] = course['contentVersion'].toString();
      request.files.add(http.MultipartFile(
        'file', stream, file.size,
        filename: file.name,
        contentType: MediaType.parse(contentType),
      ));
      final sent = await request.send().timeout(const Duration(minutes: 20));
      final response = await http.Response.fromStream(sent);
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث الدورة.');
      if (mounted) setState(() {
        _course = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _courseEditorMessage = kind == 'video'
            ? 'تم رفع فيديو الدورة وربطه بها'
            : 'تم رفع ملف PDF وربطه بالدورة';
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('محتوى الدورة')),
          body: FutureBuilder<Map<String, dynamic>>(
            future: _course,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('تعذر تحميل الدورة: ${snapshot.error}'));
              }
              final course = snapshot.data!;
              final levels = (course['levelRefs'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              final courseAssessments = (course['assessments'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              final courseMedia = course['media'] is Map
                  ? Map<String, dynamic>.from(course['media'] as Map)
                  : <String, dynamic>{};
              final courseVideos = (courseMedia['videos'] as List? ?? const []).whereType<Map>().toList();
              final coursePdfs = (courseMedia['pdfs'] as List? ?? const []).whereType<Map>().toList();
              final courseImages = (courseMedia['images'] as List? ?? const []).whereType<Map>().toList();
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(_localizedText(course['title']) ?? widget.courseId,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(_localizedText(course['description']) ?? ''),
                  if (_isAssignedInstructor) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text('طلاب الدورة ومتابعة تقدمهم',
                              style: Theme.of(context).textTheme.titleLarge),
                        ),
                        IconButton(
                          tooltip: 'تحديث تقدم الطلاب',
                          onPressed: () => setState(() {
                            _instructorLearners = _loadInstructorLearners();
                          }),
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _instructorLearners,
                      builder: (context, learnerSnapshot) {
                        if (learnerSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (learnerSnapshot.hasError) {
                          return _StatusCard(
                            icon: Icons.warning_amber_outlined,
                            title: 'تعذر تحميل قائمة الطلاب',
                            message: learnerSnapshot.error.toString(),
                            action: TextButton.icon(
                              onPressed: () => setState(() {
                                _instructorLearners = _loadInstructorLearners();
                              }),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                          );
                        }
                        final learners = learnerSnapshot.data ?? const <Map<String, dynamic>>[];
                        final search = _learnerSearchController.text.trim().toLowerCase();
                        final visibleLearners = learners.where((learner) {
                          final email = learner['email']?.toString().toLowerCase() ?? '';
                          if (search.isNotEmpty && !email.contains(search)) return false;
                          if (_learnerStatusFilter != 'all' &&
                              learner['enrollmentStatus']?.toString() != _learnerStatusFilter) {
                            return false;
                          }
                          final hasCertificate = learner['hasIssuedCertificate'] == true;
                          if (_learnerCertificateFilter == 'issued' && !hasCertificate) return false;
                          if (_learnerCertificateFilter == 'not_issued' && hasCertificate) return false;
                          final tracked = (learner['trackedLessons'] as num?)?.toInt() ?? 0;
                          final completedLessons = (learner['completedLessons'] as num?)?.toInt() ?? 0;
                          final progressStage = tracked == 0
                              ? 'not_started'
                              : completedLessons >= tracked
                                  ? 'completed'
                                  : 'in_progress';
                          if (_learnerProgressFilter != 'all' &&
                              progressStage != _learnerProgressFilter) return false;
                          return true;
                        }).toList();
                        visibleLearners.sort((a, b) {
                          switch (_learnerSortOrder) {
                            case 'progress_low':
                              return ((a['averageProgressPercent'] as num?)?.toDouble() ?? 0)
                                  .compareTo((b['averageProgressPercent'] as num?)?.toDouble() ?? 0);
                            case 'progress_high':
                              return ((b['averageProgressPercent'] as num?)?.toDouble() ?? 0)
                                  .compareTo((a['averageProgressPercent'] as num?)?.toDouble() ?? 0);
                            case 'email':
                              return (a['email']?.toString() ?? '')
                                  .toLowerCase().compareTo((b['email']?.toString() ?? '').toLowerCase());
                            default:
                              final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                              final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                              return (bDate?.millisecondsSinceEpoch ?? 0)
                                  .compareTo(aDate?.millisecondsSinceEpoch ?? 0);
                          }
                        });
                        if (learners.isEmpty) {
                          return const _StatusCard(
                            icon: Icons.people_outline,
                            title: 'لا يوجد طلاب مسجلون بعد',
                            message: 'ستظهر هنا حسابات الطلاب الذين التحقوا بهذه الدورة مع تقدمهم التعليمي.',
                          );
                        }
                        final completed = learners.where((item) =>
                            item['enrollmentStatus'] == 'completed').length;
                        final certificates = learners.where((item) =>
                            item['hasIssuedCertificate'] == true).length;
                        final notStarted = learners.where((item) =>
                            ((item['trackedLessons'] as num?)?.toInt() ?? 0) == 0).length;
                        final learning = learners.where((item) {
                          final tracked = (item['trackedLessons'] as num?)?.toInt() ?? 0;
                          final done = (item['completedLessons'] as num?)?.toInt() ?? 0;
                          return tracked > 0 && done < tracked;
                        }).length;
                        final lessonCompleted = learners.where((item) {
                          final tracked = (item['trackedLessons'] as num?)?.toInt() ?? 0;
                          final done = (item['completedLessons'] as num?)?.toInt() ?? 0;
                          return tracked > 0 && done >= tracked;
                        }).length;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _learnerSearchController,
                              decoration: InputDecoration(
                                labelText: 'البحث عن طالب بالبريد الإلكتروني',
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: _learnerSearchController.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'مسح البحث',
                                        onPressed: () {
                                          _learnerSearchController.clear();
                                          setState(() {});
                                        },
                                        icon: const Icon(Icons.close),
                                      ),
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                SizedBox(
                                  width: 220,
                                  child: DropdownButtonFormField<String>(
                                    value: _learnerStatusFilter,
                                    decoration: const InputDecoration(
                                      labelText: 'حالة الالتحاق',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(value: 'all', child: Text('كل الحالات')),
                                      DropdownMenuItem(value: 'active', child: Text('نشط')),
                                      DropdownMenuItem(value: 'completed', child: Text('مكتمل')),
                                    ],
                                    onChanged: (value) => setState(() =>
                                        _learnerStatusFilter = value ?? 'all'),
                                  ),
                                ),
                                SizedBox(
                                  width: 220,
                                  child: DropdownButtonFormField<String>(
                                    value: _learnerSortOrder,
                                    decoration: const InputDecoration(
                                      labelText: 'ترتيب الطلاب',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(value: 'recent', child: Text('الأحدث نشاطاً')),
                                      DropdownMenuItem(value: 'progress_low', child: Text('الأقل تقدماً أولاً')),
                                      DropdownMenuItem(value: 'progress_high', child: Text('الأعلى تقدماً أولاً')),
                                      DropdownMenuItem(value: 'email', child: Text('حسب البريد الإلكتروني')),
                                    ],
                                    onChanged: (value) => setState(() =>
                                        _learnerSortOrder = value ?? 'recent'),
                                  ),
                                ),
                                SizedBox(
                                  width: 220,
                                  child: DropdownButtonFormField<String>(
                                    value: _learnerProgressFilter,
                                    decoration: const InputDecoration(
                                      labelText: 'مرحلة التقدم',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(value: 'all', child: Text('كل مراحل التقدم')),
                                      DropdownMenuItem(value: 'not_started', child: Text('لم يبدأ')),
                                      DropdownMenuItem(value: 'in_progress', child: Text('قيد التعلم')),
                                      DropdownMenuItem(value: 'completed', child: Text('أكمل الدروس المتتبعة')),
                                    ],
                                    onChanged: (value) => setState(() =>
                                        _learnerProgressFilter = value ?? 'all'),
                                  ),
                                ),
                                SizedBox(
                                  width: 220,
                                  child: DropdownButtonFormField<String>(
                                    value: _learnerCertificateFilter,
                                    decoration: const InputDecoration(
                                      labelText: 'حالة الشهادة',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(value: 'all', child: Text('كل الشهادات')),
                                      DropdownMenuItem(value: 'issued', child: Text('صدرت الشهادة')),
                                      DropdownMenuItem(value: 'not_issued', child: Text('لم تصدر')),
                                    ],
                                    onChanged: (value) => setState(() =>
                                        _learnerCertificateFilter = value ?? 'all'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                Chip(label: Text('الطلاب: ${learners.length}')),
                                Chip(label: Text('المعروضون: ${visibleLearners.length}')),
                                Chip(label: Text('مكتملة: $completed')),
                                Chip(label: Text('شهادات صادرة: $certificates')),
                                Chip(label: Text('لم يبدأوا: $notStarted')),
                                Chip(label: Text('قيد التعلم: $learning')),
                                Chip(label: Text('أكملوا الدروس: $lessonCompleted')),
                              ],
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: OutlinedButton.icon(
                                onPressed: () => _copyLearnerProgressCsv(visibleLearners),
                                icon: const Icon(Icons.file_download_outlined),
                                label: Text('تصدير الطلاب الظاهرين CSV (${visibleLearners.length})'),
                              ),
                            ),
                            if (visibleLearners.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(12),
                                child: Text('لا توجد نتائج مطابقة للبحث.'),
                              ),
                            for (final learner in visibleLearners)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.person_outline),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(learner['email']?.toString() ?? 'طالب',
                                                style: Theme.of(context).textTheme.titleSmall),
                                          ),
                                          if (learner['hasIssuedCertificate'] == true)
                                            const Tooltip(
                                              message: 'صدرت شهادة إتمام',
                                              child: Icon(Icons.workspace_premium_outlined),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      LinearProgressIndicator(
                                        value: ((learner['averageProgressPercent'] as num?)?.toDouble() ?? 0)
                                            .clamp(0, 100) / 100,
                                      ),
                                      const SizedBox(height: 6),
                                      Text('التقدم: ${learner['averageProgressPercent'] ?? 0}%'
                                          ' • الدروس المكتملة: ${learner['completedLessons'] ?? 0}'
                                          ' من ${learner['trackedLessons'] ?? 0}'),
                                      Text('محاولات الاختبارات: ${learner['assessmentAttempts'] ?? 0}'
                                          ' • متوسط الدرجات: ${learner['averageAssessmentScore'] ?? '—'}'),
                                      Text('آخر نشاط: ${learner['lastActivityAt'] ?? 'لم يبدأ بعد'}'),
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: TextButton.icon(
                                          onPressed: learner['enrollmentId'] == null
                                              ? null
                                              : () => _showLearnerAssessmentAttempts(learner['enrollmentId'].toString()),
                                          icon: const Icon(Icons.quiz_outlined),
                                          label: const Text('عرض تفاصيل محاولات الاختبارات'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                  if (_canEditCourse) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _editCourse(course),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('تحرير الدورة والمناهج والاختبارات'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _addLevel(course),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة مستوى'),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () => _uploadCourseMedia(course, 'video'),
                          icon: const Icon(Icons.video_call_outlined),
                          label: const Text('رفع فيديو للدورة'),
                        ),
                        TextButton.icon(
                          onPressed: () => _uploadCourseMedia(course, 'pdf'),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('رفع PDF للدورة'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _instructorEmail,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'بريد المدرب الموجود في الأكاديمية',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _assignInstructor,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('إسناد المدرب لهذه الدورة'),
                    ),
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      onPressed: _unassignInstructor,
                      icon: const Icon(Icons.person_remove_alt_1),
                      label: const Text('إلغاء إسناد المدرب من الدورة'),
                    ),
                    const SizedBox(height: 12),
                    Text('المدربون المكلّفون بالدورة', style: Theme.of(context).textTheme.titleMedium),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _assignedInstructors,
                      builder: (context, instructorSnapshot) {
                        if (instructorSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(8),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (instructorSnapshot.hasError) {
                          return Text(instructorSnapshot.error.toString());
                        }
                        final instructors = instructorSnapshot.data ?? const <Map<String, dynamic>>[];
                        if (instructors.isEmpty) return const Text('لم يتم إسناد مدربين لهذه الدورة بعد.');
                        return Column(
                          children: [
                            for (final instructor in instructors)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.person_outline),
                                title: Text(instructor['email'].toString()),
                                subtitle: Text('تاريخ الإسناد: ${instructor['assignedAt']}'),
                                trailing: IconButton(
                                  tooltip: 'إلغاء إسناد هذا المدرب',
                                  icon: const Icon(Icons.person_remove_alt_1),
                                  onPressed: () => _unassignInstructor(instructor['email'].toString()),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (_courseEditorMessage != null) Text(_courseEditorMessage!),
                  ],
                                    if (_canViewPrivate || courseVideos.isNotEmpty || coursePdfs.isNotEmpty || courseImages.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('ملفات الدورة', style: Theme.of(context).textTheme.titleLarge),
                    if (_canViewPrivate) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _uploadCourseMedia(course, 'video'),
                            icon: const Icon(Icons.video_library_outlined),
                            label: const Text('رفع فيديو للدورة'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _uploadCourseMedia(course, 'pdf'),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            label: const Text('رفع PDF للدورة'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _uploadCourseMedia(course, 'image'),
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('رفع صورة للدورة'),
                          ),
                        ],
                      ),
                      if (_courseEditorMessage != null) Text(_courseEditorMessage!),
                    ],
                    for (final video in courseVideos)
                      ListTile(
                        leading: const Icon(Icons.play_circle_outline),
                        title: const Text('فيديو الدورة'),
                        onTap: () => _openCourseMedia(video['assetId'].toString(), 'video'),
                      ),
                    for (final pdf in coursePdfs)
                      ListTile(
                        leading: const Icon(Icons.picture_as_pdf_outlined),
                        title: const Text('ملف PDF للدورة'),
                        onTap: () => _openCourseMedia(pdf['assetId'].toString(), 'pdf'),
                      ),
                    for (final image in courseImages)
                      _PrivateLessonImage(
                        assetId: image['assetId'].toString(),
                        title: 'صورة الدورة',
                      ),
                  ],
                  const SizedBox(height: 16),
                  if (!_canViewPrivate)
                    FilledButton.icon(
                      onPressed: _enrolling || _enrollmentId != null ? null : _enroll,
                      icon: _enrolling
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.school_outlined),
                      label: Text(_enrollmentId == null ? 'التحاق بالدورة' : 'أنت مسجل في الدورة'),
                    ),
                  if (_enrollmentMessage != null && !_canViewPrivate) ...[
                    const SizedBox(height: 8),
                    Text(_enrollmentMessage!),
                  ],
                  if (courseAssessments.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text('اختبارات الدورة', style: Theme.of(context).textTheme.titleLarge),
                    for (final assessment in courseAssessments)
                      ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localizedText(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('${(assessment['questions'] as List? ?? const []).length} أسئلة • الإصدار ${assessment['version'] ?? 1}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AssessmentPage(
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            levelId: null,
                            assessment: assessment,
                          ),
                        )),
                      ),
                  ],
                  const SizedBox(height: 20),
                  Text('المستويات', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  for (final level in levels)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.layers_outlined),
                        title: Text(_localizedText(level['title']) ?? level['id'].toString()),
                        subtitle: Text('المستوى • ${level['status'] ?? 'draft'}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => LevelDetailPage(
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            levelId: level['id'].toString(),
                            enrollmentId: _enrollmentId,
                          ),
                        )),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
}

class LevelDetailPage extends StatefulWidget {
  const LevelDetailPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    this.enrollmentId,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final String? enrollmentId;

  @override
  State<LevelDetailPage> createState() => _LevelDetailPageState();
}

class _LevelDetailPageState extends State<LevelDetailPage> {
  late Future<Map<String, dynamic>> _level;
  late Future<List<Map<String, dynamic>>> _liveSessions;
  bool _canEditContent = false;
  String? _authoringMessage;

  Future<void> _checkAdminRole() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200 && mounted) {
        final profile = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
        final memberships = (profile['memberships'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        final matchingMemberships = memberships.where((item) =>
            item['academyId'] == widget.academyId
            && item['status'] == 'active'
            && (item['role'] == 'academy_admin' || item['role'] == 'instructor')).toList();
        final membership = matchingMemberships.isEmpty ? null : matchingMemberships.first;
        if (profile['role'] == 'super_admin' || membership != null) {
          final adminResponse = await http.get(
            Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (adminResponse.statusCode == 200 && mounted) {
            setState(() {
              _canEditContent = true;
              _level = Future.value(Map<String, dynamic>.from(jsonDecode(adminResponse.body) as Map));
            });
          }
        }
      }
    } catch (_) {}
  }



  Future<List<Map<String, dynamic>>> _loadLiveSessions() async {
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null) return [];
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/live-sessions'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 403 || response.statusCode == 404) return [];
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الجلسات المباشرة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('قائمة الجلسات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> _joinMeet(String meetingUrl) async {
    final uri = Uri.tryParse(meetingUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.toLowerCase() != 'meet.google.com') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط Google Meet غير صالح')),
      );
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح Google Meet')),
      );
    }
  }

  List<Widget> _liveSessionTiles(List<Map<String, dynamic>> sessions) => [
        for (final session in sessions)
          Card(
            child: ListTile(
              leading: const Icon(Icons.video_call_outlined),
              title: Text(_localizedText(session['title']) ?? 'جلسة مباشرة'),
              subtitle: Text(session['startsAt']?.toString() ?? ''),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => _joinMeet(session['meetingUrl']?.toString() ?? ''),
            ),
          ),
      ];

  Future<void> _addLiveSession(Map<String, dynamic> level) async {
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final meetingUrl = TextEditingController();
    final startsAt = TextEditingController(
      text: DateTime.now().add(const Duration(hours: 1)).toUtc().toIso8601String(),
    );
    final endsAt = TextEditingController(
      text: DateTime.now().add(const Duration(hours: 2)).toUtc().toIso8601String(),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('جدولة جلسة Google Meet'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الجلسة بالعربية')),
                  TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الجلسة بالإنجليزية')),
                  TextField(controller: meetingUrl, decoration: const InputDecoration(labelText: 'رابط Google Meet')),
                  TextField(controller: startsAt, decoration: const InputDecoration(labelText: 'بداية الجلسة (ISO 8601 / UTC)')),
                  TextField(controller: endsAt, decoration: const InputDecoration(labelText: 'نهاية الجلسة (ISO 8601 / UTC)')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الجلسة')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      setState(() => _authoringMessage = 'انتهت جلسة الدخول.');
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
    try {
      final sessionId = 'meet-${DateTime.now().millisecondsSinceEpoch}';
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/live-sessions'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'expectedVersion': level['version'],
          'session': {
            'id': sessionId,
            'provider': 'google_meet',
            'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
            'meetingUrl': meetingUrl.text.trim(),
            'startsAt': startsAt.text.trim(),
            'endsAt': endsAt.text.trim(),
          },
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر جدولة الجلسة');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم حفظ الجلسة لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _liveSessions = _loadLiveSessions();
        _authoringMessage = 'تمت إضافة جلسة Google Meet';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
    }
  }

  Future<void> _openMedia(String assetId, String kind, String title, {String? lessonId}) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول لعرض المحتوى')),
      );
      return;
    }
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/media/$assetId/access'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر فتح الوسائط');
      }
      final streamUrl = (body as Map)['streamUrl'].toString();
      if (kind == 'video') {
        if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VideoPlayerPage(
            title: title,
            streamUrl: streamUrl,
            academyId: widget.academyId,
            courseId: widget.courseId,
            levelId: widget.levelId,
            lessonId: lessonId,
            enrollmentId: widget.enrollmentId,
            accessToken: token,
          ),
        ));
      } else {
        final opened = await launchUrl(
          Uri.parse(streamUrl),
          mode: LaunchMode.externalApplication,
        );
        if (!opened && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذر فتح ملف PDF')),
          );
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  List<Widget> _mediaActions(Object? rawMedia, {String? lessonId}) {
    if (rawMedia is! Map) return const [];
    final media = Map<String, dynamic>.from(rawMedia);
    final videos = (media['videos'] as List? ?? const []).whereType<Map>();
    final pdfs = (media['pdfs'] as List? ?? const []).whereType<Map>();
    final images = (media['images'] as List? ?? const []).whereType<Map>();
    return [
      for (final image in images)
        _PrivateLessonImage(
          assetId: image['assetId'].toString(),
          title: 'صورة تعليمية',
        ),
      for (final video in videos)
        ListTile(
          leading: const Icon(Icons.play_circle_outline),
          title: const Text('فيديو تعليمي'),
          onTap: () => _openMedia(video['assetId'].toString(), 'video', 'فيديو تعليمي', lessonId: lessonId),
        ),
      for (final pdf in pdfs)
        ListTile(
          leading: const Icon(Icons.picture_as_pdf_outlined),
          title: const Text('ملف PDF تعليمي'),
          onTap: () => _openMedia(pdf['assetId'].toString(), 'pdf', 'ملف تعليمي'),
        ),
    ];
  }


  Future<void> _uploadMedia(
    Map<String, dynamic> level,
    String kind, {
    String? unitId,
    String? lessonId,
  }) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'video'
          ? ['mp4', 'webm']
          : kind == 'image'
              ? ['jpg', 'jpeg', 'png', 'webp']
              : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : extension == 'jpg' || extension == 'jpeg'
                    ? 'image/jpeg'
                    : extension == 'png'
                        ? 'image/png'
                        : extension == 'webp'
                            ? 'image/webp'
                            : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _authoringMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      setState(() => _authoringMessage = 'انتهت جلسة الدخول.');
      return;
    }
    final stream = file.readStream ??
        (file.bytes == null ? null : Stream<List<int>>.value(file.bytes!));
    if (stream == null) {
      setState(() => _authoringMessage = 'تعذر قراءة الملف من الجهاز.');
      return;
    }
    setState(() => _authoringMessage = 'جارٍ رفع الملف...');
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/media'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['kind'] = kind;
      request.fields['expectedVersion'] = level['version'].toString();
      if (unitId != null) request.fields['unitId'] = unitId;
      if (lessonId != null) request.fields['lessonId'] = lessonId;
      request.files.add(http.MultipartFile(
        'file',
        stream,
        file.size,
        filename: file.name,
        contentType: MediaType.parse(contentType),
      ));
      final sent = await request.send().timeout(const Duration(minutes: 20));
      final response = await http.Response.fromStream(sent);
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _authoringMessage = switch (kind) {
          'video' => 'تم رفع الفيديو وربطه بالمحتوى',
          'image' => 'تم رفع الصورة وربطها بالمحتوى',
          _ => 'تم رفع PDF وربطه بالمحتوى',
        };
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Widget _buildLessonContentBlock(Map block) {
    final type = block['type']?.toString() ?? 'text';
    final text = _localizedText(block['text']) ?? '';
    switch (type) {
      case 'heading':
        return Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 10),
          child: Text(text, style: Theme.of(context).textTheme.titleLarge),
        );
      case 'code':
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(
            block['code']?.toString() ?? '',
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        );
      case 'quote':
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsetsDirectional.only(start: 14, top: 8, bottom: 8),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(width: 3, color: Theme.of(context).colorScheme.primary),
            ),
          ),
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
        );
      case 'callout':
        return Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(text.isEmpty ? (block['code']?.toString() ?? '') : text),
          ),
        );
      case 'image':
        {
          final assetId = block['assetId']?.toString() ?? '';
          if (assetId.isEmpty) {
            return ListTile(
              leading: const Icon(Icons.image_not_supported_outlined),
              title: Text(text.isEmpty ? 'صورة تعليمية' : text),
              subtitle: const Text('لم يتم ربط ملف الصورة بعد'),
            );
          }
          return _PrivateLessonImage(
            assetId: assetId,
            title: text.isEmpty ? 'صورة تعليمية' : text,
          );
        }
      default:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SelectableText(text.isNotEmpty ? text : block['code']?.toString() ?? ''),
        );
    }
  }

  Future<void> _editLevel(Map<String, dynamic> level) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(level),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير المستوى والوحدات'),
          content: SizedBox(
            width: 680,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'يمكن تعديل الوحدات وترتيبها والدروس والاختبارات والوسائط والجلسات.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ المستوى')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final replacement = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة الدخول.');
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': replacement}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ المستوى');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تم حفظ المستوى وإصدار نسخة جديدة';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _editLessonStructured(
    Map<String, dynamic> level, Map<String, dynamic> lesson,
  ) async {
    final title = lesson['title'] is Map
        ? Map<String, dynamic>.from(lesson['title'] as Map) : <String, dynamic>{};
    final blocks = ((lesson['content'] as Map?)?['blocks'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    final textIndex = blocks.indexWhere((item) => item['type'] == 'text');
    final codeIndex = blocks.indexWhere((item) => item['type'] == 'code');
    final textBlock = textIndex >= 0 ? blocks[textIndex] : <String, dynamic>{};
    final localized = textBlock['text'] is Map
        ? Map<String, dynamic>.from(textBlock['text'] as Map) : <String, dynamic>{};
    final titleAr = TextEditingController(text: title['ar']?.toString() ?? '');
    final titleEn = TextEditingController(text: title['en']?.toString() ?? '');
    final bodyAr = TextEditingController(text: localized['ar']?.toString() ?? '');
    final bodyEn = TextEditingController(text: localized['en']?.toString() ?? '');
    final code = TextEditingController(text: codeIndex >= 0 ? blocks[codeIndex]['code']?.toString() ?? '' : '');
    final language = TextEditingController(text: codeIndex >= 0 ? blocks[codeIndex]['language']?.toString() ?? 'text' : 'text');
    final headingAr = TextEditingController();
    final headingEn = TextEditingController();
    final quoteAr = TextEditingController();
    final calloutAr = TextEditingController();
    final minutes = TextEditingController(text: (lesson['estimatedMinutes'] ?? 15).toString());
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('محرر الدرس'),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الدرس بالعربية')),
                  TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الدرس بالإنجليزية')),
                  TextField(
                    controller: minutes,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'المدة التقديرية بالدقائق'),
                  ),
                  const Divider(height: 28),
                  TextField(
                    controller: bodyAr, minLines: 5, maxLines: 12,
                    decoration: const InputDecoration(labelText: 'شرح الدرس بالعربية', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bodyEn, minLines: 4, maxLines: 10,
                    decoration: const InputDecoration(labelText: 'شرح الدرس بالإنجليزية', border: OutlineInputBorder()),
                  ),
                  const Divider(height: 28),
                  TextField(controller: language, decoration: const InputDecoration(labelText: 'لغة المثال البرمجي (مثل dart أو python أو sql)')),
                  TextField(
                    controller: code, minLines: 3, maxLines: 10,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: const InputDecoration(labelText: 'مثال برمجي / نص توضيحي', border: OutlineInputBorder()),
                  ),
                  const Divider(height: 28),
                  Text('إضافة عناصر تعليمية جديدة', style: Theme.of(context).textTheme.titleMedium),
                  TextField(controller: headingAr, decoration: const InputDecoration(labelText: 'عنوان فرعي جديد بالعربية (اختياري)')),
                  TextField(controller: headingEn, decoration: const InputDecoration(labelText: 'عنوان فرعي جديد بالإنجليزية (اختياري)')),
                  TextField(controller: quoteAr, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'اقتباس أو ملاحظة (اختياري)')),
                  TextField(controller: calloutAr, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'مربع تنبيه / معلومة مهمة (اختياري)')),
                  const SizedBox(height: 8),
                  const Text('يحافظ المحرر على بقية كتل المحتوى والوسائط والاختبارات المرتبطة بالدرس.'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ التعديلات')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      final parsedMinutes = int.tryParse(minutes.text.trim());
      if (titleAr.text.trim().isEmpty || parsedMinutes == null || parsedMinutes < 0 || parsedMinutes > 1440) {
        if (mounted) setState(() => _authoringMessage = 'أدخل عنواناً عربياً ومدة صحيحة بين 0 و1440 دقيقة.');
      } else {
        final updated = Map<String, dynamic>.from(lesson);
        updated['title'] = {
          'ar': titleAr.text.trim(),
          if (titleEn.text.trim().isNotEmpty) 'en': titleEn.text.trim(),
        };
        updated['estimatedMinutes'] = parsedMinutes;
        final nextBlocks = List<Map<String, dynamic>>.from(blocks);
        if (bodyAr.text.trim().isNotEmpty || bodyEn.text.trim().isNotEmpty) {
          final nextText = <String, dynamic>{
            'type': 'text',
            'text': {
              if (bodyAr.text.trim().isNotEmpty) 'ar': bodyAr.text.trim(),
              if (bodyEn.text.trim().isNotEmpty) 'en': bodyEn.text.trim(),
            },
          };
          if (textIndex >= 0) {
            nextBlocks[textIndex] = {...nextBlocks[textIndex], ...nextText};
          } else {
            nextBlocks.insert(0, nextText);
          }
        } else if (textIndex >= 0) {
          nextBlocks.removeAt(textIndex);
        }
        final refreshedCodeIndex = nextBlocks.indexWhere((item) => item['type'] == 'code');
        if (code.text.trim().isNotEmpty) {
          final nextCode = {
            'type': 'code',
            'language': language.text.trim().isEmpty ? 'text' : language.text.trim(),
            'code': code.text,
          };
          if (refreshedCodeIndex >= 0) {
            nextBlocks[refreshedCodeIndex] = {...nextBlocks[refreshedCodeIndex], ...nextCode};
          } else {
            nextBlocks.add(nextCode);
          }
        } else if (refreshedCodeIndex >= 0) {
          nextBlocks.removeAt(refreshedCodeIndex);
        }
        if (headingAr.text.trim().isNotEmpty || headingEn.text.trim().isNotEmpty) {
          nextBlocks.add({
            'type': 'heading',
            'text': {
              if (headingAr.text.trim().isNotEmpty) 'ar': headingAr.text.trim(),
              if (headingEn.text.trim().isNotEmpty) 'en': headingEn.text.trim(),
            },
          });
        }
        if (quoteAr.text.trim().isNotEmpty) {
          nextBlocks.add({'type': 'quote', 'text': {'ar': quoteAr.text.trim()}});
        }
        if (calloutAr.text.trim().isNotEmpty) {
          nextBlocks.add({'type': 'callout', 'text': {'ar': calloutAr.text.trim()}});
        }
        final content = lesson['content'] is Map
            ? Map<String, dynamic>.from(lesson['content'] as Map) : <String, dynamic>{};
        content['blocks'] = nextBlocks;
        updated['content'] = content;
        await _saveLessonDocument(level, updated);
      }
    }
    for (final controller in [titleAr, titleEn, bodyAr, bodyEn, code, language, minutes, headingAr, headingEn, quoteAr, calloutAr]) {
      controller.dispose();
    }
  }

  Future<void> _editLesson(Map<String, dynamic> level, Map<String, dynamic> lesson) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(lesson),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير محتوى الدرس بالكامل'),
          content: SizedBox(
            width: 680,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'يمكن تعديل العنوان والمحتوى والكتل البرمجية والوسائط والملفات والمراجع.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الدرس')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final updated = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      await _saveLessonDocument(level, updated);
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = 'صيغة JSON غير صحيحة: $error');
    } finally {
      controller.dispose();
    }
  }

  Future<void> _saveLessonDocument(Map<String, dynamic> level, Map<String, dynamic> lesson) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final lessonId = lesson['id'].toString();
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/lessons/$lessonId'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': lesson}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ الدرس');
      }
      if (mounted) {
        setState(() {
          _level = Future.value(Map<String, dynamic>.from(body as Map));
          _authoringMessage = 'تم حفظ الدرس وإصدار المستوى الجديد';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addLesson(Map<String, dynamic> level) async {
    final units = (level['units'] as List? ?? const []).whereType<Map>().toList();
    if (units.isEmpty) {
      setState(() => _authoringMessage = 'أضف وحدة إلى المستوى أولاً.');
      return;
    }
    final unit = Map<String, dynamic>.from(units.first);
    final unitId = unit['id'].toString();
    final existing = (unit['lessons'] as List? ?? const []).whereType<Map>().toList();
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final contentAr = TextEditingController();
    String placement = 'end';
    String? anchor = existing.isEmpty ? null : existing.first['id'].toString();
    final request = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إضافة درس إلى المستوى'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الدرس')),
                    TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الدرس بالعربية')),
                    TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الدرس بالإنجليزية')),
                    TextField(controller: contentAr, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'محتوى الدرس')),
                    DropdownButtonFormField<String>(
                      value: placement,
                      decoration: const InputDecoration(labelText: 'موضع الدرس'),
                      items: existing.isEmpty
                          ? const [DropdownMenuItem(value: 'end', child: Text('نهاية الوحدة'))]
                          : const [
                              DropdownMenuItem(value: 'before', child: Text('قبل درس')),
                              DropdownMenuItem(value: 'after', child: Text('بعد درس')),
                              DropdownMenuItem(value: 'end', child: Text('نهاية الوحدة')),
                            ],
                      onChanged: (value) => refreshDialog(() => placement = value ?? 'end'),
                    ),
                    if (placement != 'end' && existing.isNotEmpty)
                      DropdownButtonFormField<String>(
                        value: anchor,
                        decoration: const InputDecoration(labelText: 'الدرس المرجعي'),
                        items: existing.map((item) => DropdownMenuItem(
                          value: item['id'].toString(),
                          child: Text(_localizedText(item['title']) ?? item['id'].toString()),
                        )).toList(),
                        onChanged: (value) => refreshDialog(() => anchor = value),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, {
                  'id': id.text.trim(),
                  'titleAr': titleAr.text.trim(),
                  'titleEn': titleEn.text.trim(),
                  'contentAr': contentAr.text,
                  'placement': placement,
                  'anchor': anchor,
                }),
                child: const Text('إضافة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (request == null) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    if ((request['id'] as String).isEmpty || (request['titleAr'] as String).isEmpty) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      setState(() => _authoringMessage = 'أدخل معرّف الدرس وعنوانه العربي.');
      return;
    }
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/lessons'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'unitId': unitId,
          'placement': request['placement'],
          'anchorLessonId': request['anchor'],
          'expectedVersion': level['version'],
          'lesson': {
            'id': request['id'],
            'title': {'ar': request['titleAr'], 'en': request['titleEn']},
            'order': 1000,
            'status': 'draft',
            'estimatedMinutes': 15,
            'content': {'blocks': [
              {'type': 'text', 'text': {'ar': request['contentAr'], 'en': ''}}
            ]},
            'media': {'videos': [], 'pdfs': []},
            'assessmentRefs': [],
            'prerequisites': [],
            'contentVersion': 1,
          },
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر إضافة الدرس');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تمت إضافة الدرس في الموضع المحدد';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
    }
  }


  Future<void> _editAssessment(Map<String, dynamic> level, Map<String, dynamic> assessment) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(assessment),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير الاختبار والأسئلة'),
          content: SizedBox(
            width: 640,
            child: TextField(
              controller: controller,
              minLines: 12,
              maxLines: 24,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'حرّر JSON الاختبار، الأسئلة، الخيارات، الإجابات الصحيحة والتصحيح.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الاختبار')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final replacement = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير.');
      final assessmentId = assessment['id'].toString();
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/assessments/$assessmentId'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': replacement}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ الاختبار');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تم حفظ الاختبار وتحديث إصداره';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _addAssessment(Map<String, dynamic> level) async {
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final questionId = TextEditingController(text: 'question-1');
    final promptAr = TextEditingController();
    final promptEn = TextEditingController();
    final answer = TextEditingController();
    final optionA = TextEditingController();
    final optionB = TextEditingController();
    String type = 'single_choice';
    final request = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إنشاء اختبار جديد'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الاختبار')),
                    TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الاختبار بالعربية')),
                    TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الاختبار بالإنجليزية')),
                    const Divider(height: 28),
                    DropdownButtonFormField<String>(
                      value: type,
                      decoration: const InputDecoration(labelText: 'نوع السؤال الأول'),
                      items: const [
                        DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد (إجابة واحدة)')),
                        DropdownMenuItem(value: 'multiple_choice', child: Text('اختيار متعدد (عدة إجابات صحيحة)')),
                        DropdownMenuItem(value: 'short_answer', child: Text('إجابة قصيرة')),
                      ],
                      onChanged: (value) => refresh(() => type = value ?? 'single_choice'),
                    ),
                    TextField(controller: questionId, decoration: const InputDecoration(labelText: 'معرّف السؤال')),
                    TextField(controller: promptAr, decoration: const InputDecoration(labelText: 'نص السؤال بالعربية')),
                    TextField(controller: promptEn, decoration: const InputDecoration(labelText: 'نص السؤال بالإنجليزية')),
                    if (type == 'single_choice') ...[
                      TextField(controller: optionA, decoration: const InputDecoration(labelText: 'الخيار الأول')),
                      TextField(controller: optionB, decoration: const InputDecoration(labelText: 'الخيار الثاني')),
                      TextField(
                        controller: answer,
                        decoration: InputDecoration(
                          labelText: type == 'multiple_choice'
                              ? 'معرّفات الإجابات الصحيحة مفصولة بفواصل'
                              : 'معرّف الإجابة الصحيحة (option-1 أو option-2)',
                        ),
                      ),
                    ] else
                      TextField(
                        controller: answer,
                        decoration: const InputDecoration(labelText: 'الإجابة النصية الصحيحة'),
                        helperText: 'تُحفظ الإجابة الصحيحة في الخادم ولا تُعرض للطالب.',
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إنشاء الاختبار')),
            ],
          ),
        ),
      ),
    );
    if (request != true) {
      for (final controller in [id, titleAr, titleEn, questionId, promptAr, promptEn, answer, optionA, optionB]) {
        controller.dispose();
      }
      return;
    }
    final valid = id.text.trim().isNotEmpty && titleAr.text.trim().isNotEmpty
        && questionId.text.trim().isNotEmpty && promptAr.text.trim().isNotEmpty
        && answer.text.trim().isNotEmpty
        && (type == 'short_answer' || (optionA.text.trim().isNotEmpty && optionB.text.trim().isNotEmpty
            && answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).toSet().isNotEmpty
            && answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).every((value) => ['option-1', 'option-2'].contains(value))
            && (type != 'single_choice' || answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).length == 1)));
    if (!valid) {
      setState(() => _authoringMessage = 'أكمل الحقول المطلوبة وتأكد من معرّف الإجابة الصحيحة.');
      for (final controller in [id, titleAr, titleEn, questionId, promptAr, promptEn, answer, optionA, optionB]) {
        controller.dispose();
      }
      return;
    }
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة الدخول.');
      final replacement = Map<String, dynamic>.from(level);
      final assessments = (replacement['assessments'] as List? ?? const [])
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
      if (assessments.any((item) => item['id'] == id.text.trim())) {
        throw Exception('معرّف الاختبار مستخدم مسبقاً.');
      }
      final question = <String, dynamic>{
        'id': questionId.text.trim(),
        'type': type,
        'points': 1,
        'prompt': {'ar': promptAr.text.trim(), if (promptEn.text.trim().isNotEmpty) 'en': promptEn.text.trim()},
        if (type == 'short_answer')
          'correctTextAnswers': [answer.text.trim()]
        else ...{
          'options': [
            {'id': 'option-1', 'text': {'ar': optionA.text.trim()}},
            {'id': 'option-2', 'text': {'ar': optionB.text.trim()}},
          ],
          'correctOptionIds': answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).toSet().toList(),
        },
      };
      assessments.add({
        'id': id.text.trim(),
        'title': {'ar': titleAr.text.trim(), if (titleEn.text.trim().isNotEmpty) 'en': titleEn.text.trim()},
        'scope': 'level',
        'questions': [question],
        'status': 'draft',
        'version': 1,
      });
      replacement['assessments'] = assessments;
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': replacement}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر إنشاء الاختبار');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تم إنشاء الاختبار كمسودة. سيخضع للمراجعة قبل نشره للطلاب.';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      for (final controller in [id, titleAr, titleEn, questionId, promptAr, promptEn, answer, optionA, optionB]) {
        controller.dispose();
      }
    }
  }

  Future<void> _markLessonCompleted(String lessonId) async {
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (token == null || enrollmentId == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول والتحق بالدورة أولاً')),
      );
      return;
    }
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/progress'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
          'levelId': widget.levelId,
          'lessonId': lessonId,
          'state': 'completed',
          'progressPercent': 100,
          'lastPositionSeconds': 0,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 204) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر حفظ التقدم');
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل إكمال الدرس')),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _level = _loadDocument(
      '/api/v1/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}',
    );
    _liveSessions = _loadLiveSessions();
    _checkAdminRole();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('دروس المستوى')),
          body: FutureBuilder<Map<String, dynamic>>(
            future: _level,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('تعذر تحميل المستوى: ${snapshot.error}'));
              }
              final level = snapshot.data!;
              final units = (level['units'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              final assessments = (level['assessments'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(_localizedText(level['title']) ?? widget.levelId,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  if (_canEditContent) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: () => _editLevel(level),
                        icon: const Icon(Icons.tune),
                        label: const Text('تحرير المستوى والوحدات'),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: () => _addLesson(level),
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة درس'),
                      ),
                    ),
                  ],
                  if (_authoringMessage != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(_authoringMessage!),
                    ),
                  if (_canEditContent) ...[
                    Text('جلسات Google Meet', style: Theme.of(context).textTheme.titleLarge),
                    OutlinedButton.icon(
                      onPressed: () => _addLiveSession(level),
                      icon: const Icon(Icons.video_call_outlined),
                      label: const Text('جدولة جلسة مباشرة'),
                    ),
                    ..._liveSessionTiles(
                      (level['liveSessions'] as List? ?? const [])
                          .whereType<Map>()
                          .map((item) => Map<String, dynamic>.from(item))
                          .where((item) => item['status'] == 'scheduled')
                          .toList(),
                    ),
                  ] else if (widget.enrollmentId != null)
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _liveSessions,
                      builder: (context, sessionsSnapshot) {
                        if (sessionsSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: LinearProgressIndicator(),
                          );
                        }
                        final sessions = sessionsSnapshot.data ?? const [];
                        if (sessions.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                            ..._liveSessionTiles(sessions),
                          ],
                        );
                      },
                    ),
                  ..._mediaActions(level['media']),
                  if (_canEditContent) ...[
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _uploadMedia(level, 'video'),
                          icon: const Icon(Icons.video_call_outlined),
                          label: const Text('رفع فيديو للمستوى'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _uploadMedia(level, 'pdf'),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('رفع PDF للمستوى'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _uploadMedia(level, 'image'),
                          icon: const Icon(Icons.image_outlined),
                          label: const Text('رفع صورة للمستوى'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (final unit in units) ...[
                    ..._mediaActions(unit['media']),
                    if (_canEditContent)
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: () => _uploadMedia(level, 'video', unitId: unit['id'].toString()),
                            icon: const Icon(Icons.video_call_outlined),
                            label: const Text('فيديو للوحدة'),
                          ),
                          TextButton.icon(
                            onPressed: () => _uploadMedia(level, 'pdf', unitId: unit['id'].toString()),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            label: const Text('PDF للوحدة'),
                          ),
                          TextButton.icon(
                            onPressed: () => _uploadMedia(level, 'image', unitId: unit['id'].toString()),
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('صورة للوحدة'),
                          ),
                        ],
                      ),
                    Text(_localizedText(unit['title']) ?? 'الوحدة',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    for (final rawLesson in (unit['lessons'] as List? ?? const []))
                      if (rawLesson is Map)
                        Card(
                          child: ExpansionTile(
                            leading: const Icon(Icons.play_lesson_outlined),
                            title: Text(_localizedText(rawLesson['title']) ?? 'درس'),
                            subtitle: Text('الحالة: ${rawLesson['status'] ?? 'draft'}'),
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final block in ((rawLesson['content'] as Map?)?['blocks'] as List? ?? const []))
                                      if (block is Map)
                                        _buildLessonContentBlock(block),
                                    ..._mediaActions(rawLesson['media'], lessonId: rawLesson['id'].toString()),
                                    if (_canEditContent)
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          TextButton.icon(
                                            onPressed: () => _uploadMedia(level, 'video', lessonId: rawLesson['id'].toString()),
                                            icon: const Icon(Icons.video_call_outlined),
                                            label: const Text('فيديو للدرس'),
                                          ),
                                          TextButton.icon(
                                            onPressed: () => _uploadMedia(level, 'pdf', lessonId: rawLesson['id'].toString()),
                                            icon: const Icon(Icons.picture_as_pdf_outlined),
                                            label: const Text('PDF للدرس'),
                                          ),
                                          TextButton.icon(
                                            onPressed: () => _uploadMedia(level, 'image', lessonId: rawLesson['id'].toString()),
                                            icon: const Icon(Icons.image_outlined),
                                            label: const Text('صورة للدرس'),
                                          ),
                                        ],
                                      ),
                                    if (_canEditContent)
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: () => _editLessonStructured(level, Map<String, dynamic>.from(rawLesson)),
                                            icon: const Icon(Icons.edit_note_outlined),
                                            label: const Text('محرر الدرس'),
                                          ),
                                          TextButton.icon(
                                            onPressed: () => _editLesson(level, Map<String, dynamic>.from(rawLesson)),
                                            icon: const Icon(Icons.code_outlined),
                                            label: const Text('تحرير JSON متقدم'),
                                          ),
                                        ],
                                      ),
                                    if (!_canEditContent)
                                      FilledButton.tonalIcon(
                                        onPressed: () => _markLessonCompleted(rawLesson['id'].toString()),
                                        icon: const Icon(Icons.check_circle_outline),
                                        label: const Text('تحديد الدرس كمكتمل'),
                                      ),
                                    if ((rawLesson['assessmentRefs'] as List? ?? const []).isNotEmpty)
                                      Text('الاختبارات المرتبطة: ${(rawLesson['assessmentRefs'] as List).length}'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 16),
                  ],
                  if (_canEditContent)
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: () => _addAssessment(level),
                        icon: const Icon(Icons.add_task_outlined),
                        label: const Text('إنشاء اختبار جديد'),
                      ),
                    ),
                  if (assessments.isNotEmpty) ...[
                    Text('اختبارات المستوى', style: Theme.of(context).textTheme.titleLarge),
                    for (final assessment in assessments)
                      ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localizedText(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('${(assessment['questions'] as List? ?? const []).length} أسئلة • الإصدار ${assessment['version'] ?? 1}'),
                        trailing: _canEditContent
                            ? IconButton(
                                tooltip: 'تحرير الاختبار',
                                onPressed: () => _editAssessment(level, assessment),
                                icon: const Icon(Icons.edit_outlined),
                              )
                            : const Icon(Icons.chevron_left),
                        onTap: _canEditContent ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AssessmentPage(
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            levelId: widget.levelId,
                            assessment: assessment,
                          ),
                        )),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      );
}



class _PrivateLessonImage extends StatefulWidget {
  const _PrivateLessonImage({required this.assetId, required this.title});

  final String assetId;
  final String title;

  @override
  State<_PrivateLessonImage> createState() => _PrivateLessonImageState();
}

class _PrivateLessonImageState extends State<_PrivateLessonImage> {
  late final Future<String> _streamUrl = _loadStreamUrl();

  Future<String> _loadStreamUrl() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول لعرض الصورة التعليمية.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/media/${widget.assetId}/access'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر فتح الصورة');
    }
    return (body as Map)['streamUrl'].toString();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _streamUrl,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return ListTile(
          leading: const Icon(Icons.image_not_supported_outlined),
          title: Text(widget.title),
          subtitle: const Text('تعذر تحميل الصورة أو لا تملك صلاحية الوصول إليها'),
        );
      }
      if (!snapshot.hasData) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                snapshot.data!,
                width: double.infinity,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Text('تعذر عرض الصورة التعليمية'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    required this.title,
    required this.streamUrl,
    this.academyId,
    this.courseId,
    this.levelId,
    this.lessonId,
    this.enrollmentId,
    this.accessToken,
    super.key,
  });

  final String title;
  final String streamUrl;
  final String? academyId;
  final String? courseId;
  final String? levelId;
  final String? lessonId;
  final String? enrollmentId;
  final String? accessToken;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  late final VideoPlayerController _controller;
  late final Future<void> _initialized;
  DateTime _lastProgressWrite = DateTime.fromMillisecondsSinceEpoch(0);
  bool _savingProgress = false;
  bool _progressWriteQueued = false;
  bool _progressCompletionQueued = false;

  bool get _canTrackProgress =>
      widget.academyId != null && widget.courseId != null &&
      widget.levelId != null && widget.lessonId != null &&
      widget.enrollmentId != null && widget.accessToken != null;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.streamUrl));
    _controller.addListener(_handlePlaybackChange);
    _initialized = _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    await _controller.initialize();
    if (_canTrackProgress) unawaited(_restorePlaybackPosition());
  }

  Future<void> _restorePlaybackPosition() async {
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/${widget.enrollmentId}/progress',
      ).replace(queryParameters: {
        'academyId': widget.academyId!,
        'courseId': widget.courseId!,
        'levelId': widget.levelId!,
        'lessonId': widget.lessonId!,
      });
      final response = await http.get(uri, headers: {
        'Authorization': 'Bearer ${widget.accessToken}',
      }).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return;
      final progress = jsonDecode(utf8.decode(response.bodyBytes));
      if (progress is! Map || progress['state'] == 'completed') return;
      final seconds = (progress['lastPositionSeconds'] as num?)?.toInt() ?? 0;
      final duration = _controller.value.duration;
      if (seconds > 0 && seconds < duration.inSeconds - 2) {
        await _controller.seekTo(Duration(seconds: seconds));
      }
    } catch (_) {
      // A progress lookup failure must never prevent the lesson video from opening.
    }
  }

  void _handlePlaybackChange() {
    if (!_canTrackProgress || !_controller.value.isInitialized) return;
    final value = _controller.value;
    if (value.isPlaying) {
      if (DateTime.now().difference(_lastProgressWrite) >= const Duration(seconds: 15)) {
        _savePlaybackProgress();
      }
    } else if (value.isInitialized && value.position > Duration.zero) {
      _savePlaybackProgress(force: true, completed: value.isCompleted);
    }
  }

  Future<void> _savePlaybackProgress({bool force = false, bool completed = false}) async {
    if (!_canTrackProgress || _savingProgress || !_controller.value.isInitialized) {
      if (_savingProgress) {
        _progressWriteQueued = true;
        _progressCompletionQueued = _progressCompletionQueued || completed;
      }
      return;
    }
    if (!force && DateTime.now().difference(_lastProgressWrite) < const Duration(seconds: 15)) return;
    final durationMs = _controller.value.duration.inMilliseconds;
    if (durationMs <= 0) return;
    final position = _controller.value.position;
    final percent = lessonPlaybackPercent(position, _controller.value.duration, completed: completed);
    _savingProgress = true;
    _lastProgressWrite = DateTime.now();
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/${widget.enrollmentId}/progress'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${widget.accessToken}',
        },
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
          'levelId': widget.levelId,
          'lessonId': widget.lessonId,
          'state': completed ? 'completed' : 'in_progress',
          'progressPercent': percent,
          'lastPositionSeconds': position.inSeconds,
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 204 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر مزامنة تقدم مشاهدة الفيديو')),
        );
      }
    } catch (_) {
      // Playback remains uninterrupted; the next checkpoint retries synchronization.
    } finally {
      _savingProgress = false;
      if (_progressWriteQueued) {
        final completed = _progressCompletionQueued;
        _progressWriteQueued = false;
        _progressCompletionQueued = false;
        if (mounted) _savePlaybackProgress(force: true, completed: completed);
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handlePlaybackChange);
    if (_canTrackProgress && _controller.value.isInitialized && _controller.value.position > Duration.zero) {
      _savePlaybackProgress(force: true, completed: _controller.value.isCompleted);
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.title)),
          body: FutureBuilder<void>(
            future: _initialized,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                if (snapshot.hasError) return Center(child: Text('تعذر تشغيل الفيديو: ${snapshot.error}'));
                return const Center(child: CircularProgressIndicator());
              }
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AspectRatio(
                        aspectRatio: _controller.value.aspectRatio > 0
                            ? _controller.value.aspectRatio : 16 / 9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            VideoPlayer(_controller),
                            Positioned(
                              right: 14,
                              bottom: 14,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.45),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Text(
                                      'Academiyat • محتوى تعليمي',
                                      style: TextStyle(color: Colors.white, fontSize: 12),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      VideoProgressIndicator(
                        _controller,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                      ),
                      IconButton.filledTonal(
                        iconSize: 32,
                        onPressed: () => setState(() {
                          _controller.value.isPlaying ? _controller.pause() : _controller.play();
                        }),
                        icon: Icon(_controller.value.isPlaying ? Icons.pause : Icons.play_arrow),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
}

class AssessmentPage extends StatefulWidget {
  const AssessmentPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    required this.assessment,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String? levelId;
  final Map<String, dynamic> assessment;

  @override
  State<AssessmentPage> createState() => _AssessmentPageState();
}

class _AssessmentPageState extends State<AssessmentPage> {
  final Map<String, Set<String>> _answers = {};
  bool _submitting = false;
  Map<String, dynamic>? _result;
  String? _error;
  List<Map<String, dynamic>> _attemptHistory = [];
  bool _loadingHistory = false;

  @override
  void initState() {
    super.initState();
    _loadAttemptHistory();
  }

  Future<void> _loadAttemptHistory() async {
    if (_loadingHistory) return;
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (token == null || enrollmentId == null) return;
    if (mounted) setState(() => _loadingHistory = true);
    try {
      final assessmentId = widget.assessment['id'].toString();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/assessments/$assessmentId/attempts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final rows = body is Map ? body['attempts'] : null;
      if (mounted && rows is List) {
        setState(() => _attemptHistory = rows.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // History is supplementary; it must not block assessment completion.
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting || _result != null) return;
    final questions = (widget.assessment['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final missing = missingAssessmentQuestionIds(questions, _answers);
    if (missing.isNotEmpty) {
      setState(() => _error = 'أجب عن جميع الأسئلة قبل إرسال الاختبار (' + missing.length.toString() + ' متبقية)');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (token == null || enrollmentId == null) {
      setState(() => _error = 'سجّل الدخول والتحق بالدورة قبل تقديم الاختبار');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final answers = _answers.map((key, value) => MapEntry(key, value.toList()));
      final assessmentId = widget.assessment['id'].toString();
      final response = await http.post(
        Uri.parse(widget.levelId == null
            ? '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/assessments/$assessmentId/attempts'
            : '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/assessments/$assessmentId/attempts'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'answers': answers}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر تصحيح الاختبار');
      }
      if (mounted) setState(() => _result = Map<String, dynamic>.from(body as Map));
      await _loadAttemptHistory();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final questions = (widget.assessment['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(_localizedText(widget.assessment['title']) ?? 'الاختبار')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            for (var index = 0; index < questions.length; index++) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${index + 1}. ${_localizedText(questions[index]['prompt']) ?? 'السؤال'}',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (questions[index]['type'] == 'short_answer')
                        TextField(
                          decoration: const InputDecoration(
                            labelText: 'اكتب إجابتك',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: _result != null ? null : (value) => setState(() {
                            _answers[questions[index]['id'].toString()] = {value};
                          }),
                        )
                      else
                      for (final rawOption in (questions[index]['options'] as List? ?? const []))
                        if (rawOption is Map)
                          if (questions[index]['type'] == 'multiple_choice'
                              || questions[index]['type'] == 'multiple_select')
                            CheckboxListTile(
                              value: _answers[questions[index]['id'].toString()]
                                      ?.contains(rawOption['id'].toString()) ?? false,
                              title: Text(_localizedText(rawOption['text']) ?? ''),
                              onChanged: _result != null ? null : (checked) {
                                setState(() {
                                  final questionId = questions[index]['id'].toString();
                                  final selected = _answers[questionId] ?? <String>{};
                                  if (checked == true) {
                                    selected.add(rawOption['id'].toString());
                                  } else {
                                    selected.remove(rawOption['id'].toString());
                                  }
                                  _answers[questionId] = selected;
                                });
                              },
                            )
                          else
                            RadioListTile<String>(
                              value: rawOption['id'].toString(),
                              groupValue: _answers[questions[index]['id'].toString()]?.isNotEmpty == true
                                  ? _answers[questions[index]['id'].toString()]!.first
                                  : null,
                              title: Text(_localizedText(rawOption['text']) ?? ''),
                              onChanged: _result != null ? null : (value) {
                                if (value != null) setState(() =>
                                    _answers[questions[index]['id'].toString()] = {value});
                              },
                            ),
                    ],
                  ),
                ),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (_attemptHistory.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('سجل محاولاتك السابقة', style: Theme.of(context).textTheme.titleMedium),
              if (_loadingHistory) const LinearProgressIndicator(),
              for (final attempt in _attemptHistory)
                Card(
                  child: ListTile(
                    leading: Icon(attempt['passed'] == true
                        ? Icons.verified_outlined : Icons.history),
                    title: Text('النتيجة: ${attempt['score'] ?? '—'} من ${attempt['maxScore'] ?? '—'}'),
                    subtitle: Text('الإصدار ${attempt['assessmentVersion'] ?? '—'} • ${attempt['passed'] == true ? 'ناجح' : 'لم يجتز'}'),
                  ),
                ),
            ],
            if (_result != null)
              Card(
                child: ListTile(
                  leading: Icon(
                    _result!['passed'] == true ? Icons.verified_outlined : Icons.info_outline,
                  ),
                  title: Text(_result!['passed'] == true ? 'اجتزت الاختبار' : 'لم تحقق درجة النجاح'),
                  subtitle: Text('النتيجة: ${_result!['score']} من ${_result!['maxScore']} • حد النجاح ${_result!['passThresholdPercent']}%'),
                ),
              ),
            FilledButton(
              onPressed: _submitting || _result != null ? null : _submit,
              child: _submitting
                  ? const CircularProgressIndicator()
                  : const Text('إرسال الإجابات والتصحيح'),
            ),
          ],
        ),
      ),
    );
  }
}

const _tokenStorage = FlutterSecureStorage();

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _academyId = TextEditingController();
  final _referralCode = TextEditingController();
  bool _registerMode = false;
  bool _busy = false;
  String? _error;
  String? _notice;
  Map<String, dynamic>? _profile;

  @override
  void initState() {
    super.initState();
    final referral = Uri.base.queryParameters['ref']?.trim();
    if (referral != null && RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(referral)) {
      _referralCode.text = referral.toLowerCase();
      _registerMode = true;
    }
    _loadProfile();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _academyId.dispose();
    _referralCode.dispose();
    super.dispose();
  }

  Future<String?> _refreshAccessToken() async {
    final refreshToken = await _tokenStorage.read(key: 'refresh_token');
    if (refreshToken == null || refreshToken.isEmpty) return null;
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refreshToken': refreshToken}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        await _tokenStorage.delete(key: 'access_token');
        await _tokenStorage.delete(key: 'refresh_token');
        return null;
      }
      final data = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
      final accessToken = data['accessToken'] as String?;
      final replacement = data['refreshToken'] as String?;
      if (accessToken == null || replacement == null) return null;
      await _tokenStorage.write(key: 'access_token', value: accessToken);
      await _tokenStorage.write(key: 'refresh_token', value: replacement);
      return accessToken;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadProfile() async {
    var token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      token = await _refreshAccessToken();
      if (token == null) return;
    }
    try {
      var response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode == 401) {
        token = await _refreshAccessToken();
        if (token != null) {
          response = await http.get(
            Uri.parse('$apiBaseUrl/api/v1/auth/me'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
        }
      }
      if (response.statusCode == 200 && mounted) {
        setState(() => _profile = Map<String, dynamic>.from(jsonDecode(response.body) as Map));
      } else if (response.statusCode == 401) {
        await _tokenStorage.delete(key: 'access_token');
        await _tokenStorage.delete(key: 'refresh_token');
      }
    } catch (_) {
      // Keep the screen usable when the API is temporarily offline.
    }
  }

  Future<void> _requestEmailAction(String endpoint) async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'أدخل بريدك الإلكتروني أولاً.');
      return;
    }
    setState(() { _busy = true; _error = null; _notice = null; });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/$endpoint'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 202) {
        final reason = decoded is Map ? decoded['title'] ?? decoded['code'] : null;
        throw Exception(reason?.toString() ?? 'تعذر إرسال رسالة البريد الإلكتروني.');
      }
      if (mounted) setState(() => _notice =
          'إذا كان البريد مرتبطاً بحساب ويحتاج إلى هذه العملية، فستصلك رسالة تحتوي على رمز صالح لفترة محدودة.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmEmail() async {
    await _requestEmailAction('email-verification/request');
    if (!mounted || _error != null || _notice == null) return;
    final tokenController = TextEditingController();
    try {
      final token = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تأكيد البريد الإلكتروني'),
          content: TextField(
            controller: tokenController,
            decoration: const InputDecoration(
              labelText: 'رمز التأكيد المرسل إلى بريدك',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, tokenController.text.trim()),
              child: const Text('تأكيد'),
            ),
          ],
        ),
      );
      if (token == null || token.isEmpty) return;
      setState(() { _busy = true; _error = null; });
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/email-verification/confirm'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'token': token}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw Exception('رمز التأكيد غير صالح أو انتهت صلاحيته.');
      if (mounted) setState(() => _notice = 'تم تأكيد بريدك الإلكتروني بنجاح.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      tokenController.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgotPassword() async {
    await _requestEmailAction('password/forgot');
    if (!mounted || _error != null || _notice == null) return;
    final tokenController = TextEditingController();
    final passwordController = TextEditingController();
    try {
      final values = await showDialog<(String, String)>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('إعادة تعيين كلمة المرور'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('أدخل الرمز الذي وصلك بالبريد وكلمة مرور جديدة لا تقل عن 12 محرفاً.'),
              const SizedBox(height: 12),
              TextField(
                controller: tokenController,
                decoration: const InputDecoration(labelText: 'رمز إعادة التعيين', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة', border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext, (tokenController.text.trim(), passwordController.text),
              ),
              child: const Text('تغيير كلمة المرور'),
            ),
          ],
        ),
      );
      if (values == null) return;
      setState(() { _busy = true; _error = null; });
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/password/reset'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'token': values.$1, 'newPassword': values.$2}),
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final reason = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(reason?.toString() ?? 'تعذرت إعادة تعيين كلمة المرور.');
      }
      await _tokenStorage.delete(key: 'access_token');
      await _tokenStorage.delete(key: 'refresh_token');
      if (mounted) setState(() {
        _profile = null;
        _password.clear();
        _notice = 'تم تغيير كلمة المرور وإنهاء جميع الجلسات. يمكنك تسجيل الدخول الآن.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      tokenController.dispose();
      passwordController.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': _email.text.trim(), 'password': _password.text}),
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['title'] ?? decoded['code'] : null;
        throw Exception(code?.toString() ?? 'تعذر تسجيل الدخول (HTTP ${response.statusCode})');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      final accessToken = data['accessToken'] as String;
      await _tokenStorage.write(key: 'access_token', value: accessToken);
      final refreshToken = data['refreshToken'] as String?;
      if (refreshToken != null) {
        await _tokenStorage.write(key: 'refresh_token', value: refreshToken);
      }
      final profileResponse = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $accessToken'},
      ).timeout(const Duration(seconds: 12));
      if (profileResponse.statusCode != 200) throw Exception('تعذر تحميل الملف الشخصي بعد الدخول.');
      if (!mounted) return;
      setState(() => _profile = Map<String, dynamic>.from(jsonDecode(profileResponse.body) as Map));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }



  Future<void> _register() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': _email.text.trim(),
          'password': _password.text,
          'academyId': _academyId.text.trim(),
        }),
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 202) {
        if (mounted) setState(() {
          _notice = decoded is Map
              ? (decoded['message']?.toString() ?? 'تحقق من بريدك الإلكتروني لإكمال إنشاء الحساب.')
              : 'تحقق من بريدك الإلكتروني لإكمال إنشاء الحساب.';
          _registerMode = false;
        });
        return;
      }
      if (response.statusCode != 200) {
        final reason = decoded is Map ? decoded['title'] ?? decoded['code'] : null;
        throw Exception(reason?.toString() ?? 'تعذر إنشاء الحساب (HTTP ${response.statusCode})');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      final accessToken = data['accessToken'] as String;
      await _tokenStorage.write(key: 'access_token', value: accessToken);
      final refreshToken = data['refreshToken'] as String?;
      if (refreshToken != null) {
        await _tokenStorage.write(key: 'refresh_token', value: refreshToken);
      }
      final profileResponse = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $accessToken'},
      ).timeout(const Duration(seconds: 12));
      if (profileResponse.statusCode != 200) throw Exception('تم إنشاء الحساب لكن تعذر تحميل الملف الشخصي.');
      var referralMessage = '';
      final referralCode = _referralCode.text.trim().toLowerCase();
      if (referralCode.isNotEmpty) {
        try {
          final attributionResponse = await http.post(
            Uri.parse('$apiBaseUrl/api/v1/referrals/attribute'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $accessToken',
            },
            body: jsonEncode({'code': referralCode}),
          ).timeout(const Duration(seconds: 10));
          if (attributionResponse.statusCode == 201) {
            referralMessage = ' وتم تسجيل إحالة صاحب الرمز.';
          } else if (attributionResponse.statusCode == 200) {
            referralMessage = ' والحساب لديه إحالة مسجلة مسبقاً.';
          } else {
            referralMessage = ' لكن رمز الإحالة غير صالح أو غير متاح.';
          }
        } catch (_) {
          referralMessage = ' وتعذر التحقق من رمز الإحالة حالياً.';
        }
      }
      if (mounted) {
        setState(() {
          _profile = Map<String, dynamic>.from(jsonDecode(profileResponse.body) as Map);
          _error = null;
          _notice = (data['membershipStatus'] == 'pending'
              ? 'تم إنشاء الحساب. طلب الانضمام ينتظر موافقة إدارة الأكاديمية.'
              : 'تم إنشاء الحساب والانضمام إلى الأكاديمية بنجاح.') + referralMessage;
          _referralCode.clear();
          _registerMode = false;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    final current = TextEditingController();
    final replacement = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تغيير كلمة المرور'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: current,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'كلمة المرور الحالية'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: replacement,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة (12 محرفاً على الأقل)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      current.dispose();
      replacement.dispose();
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/change-password'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'currentPassword': current.text,
          'newPassword': replacement.text,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر تغيير كلمة المرور');
      }
      final changeResult = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
      final replacementAccessToken = changeResult['accessToken'] as String?;
      final replacementRefreshToken = changeResult['refreshToken'] as String?;
      if (replacementAccessToken != null) {
        await _tokenStorage.write(key: 'access_token', value: replacementAccessToken);
      }
      if (replacementRefreshToken != null) {
        await _tokenStorage.write(key: 'refresh_token', value: replacementRefreshToken);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تحديث كلمة المرور بنجاح')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      current.dispose();
      replacement.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    final token = await _tokenStorage.read(key: 'access_token');
    final refreshToken = await _tokenStorage.read(key: 'refresh_token');
    if (token != null && refreshToken != null) {
      try {
        var response = await http.post(
          Uri.parse('$apiBaseUrl/api/v1/auth/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'refreshToken': refreshToken}),
        ).timeout(const Duration(seconds: 10));
        if (response.statusCode == 401) {
          final renewedAccessToken = await _refreshAccessToken();
          final renewedRefreshToken = await _tokenStorage.read(key: 'refresh_token');
          if (renewedAccessToken != null && renewedRefreshToken != null) {
            response = await http.post(
              Uri.parse('$apiBaseUrl/api/v1/auth/logout'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $renewedAccessToken',
              },
              body: jsonEncode({'refreshToken': renewedRefreshToken}),
            ).timeout(const Duration(seconds: 10));
          }
        }
      } catch (_) {
        // Clear local credentials even when the API cannot be reached.
      }
    }
    await _tokenStorage.delete(key: 'access_token');
    await _tokenStorage.delete(key: 'refresh_token');
    if (mounted) setState(() => _profile = null);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('الحساب الشخصي')),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: _profile != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const CircleAvatar(radius: 34, child: Icon(Icons.person, size: 34)),
                          const SizedBox(height: 16),
                          Text(_profile!['email']?.toString() ?? '',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 8),
                          Text('الدور: ${_profile!['role'] ?? 'student'}', textAlign: TextAlign.center),
                          if (_profile!['role'] == 'super_admin') ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => const AdminDashboardPage(),
                              )),
                              icon: const Icon(Icons.admin_panel_settings_outlined),
                              label: const Text('لوحة المدير العام'),
                            ),
                          ] else if ((_profile!['memberships'] as List? ?? const []).whereType<Map>().any((item) =>
                              item['status'] == 'active'
                              && (item['role'] == 'academy_admin' || item['role'] == 'instructor'))) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => AcademyWorkspacePage(
                                  memberships: (_profile!['memberships'] as List)
                                      .whereType<Map>()
                                      .where((item) => item['status'] == 'active'
                                          && (item['role'] == 'academy_admin' || item['role'] == 'instructor'))
                                      .map((item) => Map<String, dynamic>.from(item))
                                      .toList(),
                                ),
                              )),
                              icon: const Icon(Icons.school_outlined),
                              label: const Text('مساحة عمل الأكاديميات'),
                            ),
                          ],
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => const CreatorWorkspacePage(),
                            )),
                            icon: const Icon(Icons.video_library_outlined),
                            label: const Text('مساحة المدرس وصانع المحتوى'),
                          ),
                          if ((_profile!['memberships'] as List? ?? const []).whereType<Map>().any((item) =>
                              item['role'] == 'student' && item['status'] == 'active')) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => const StudentLearningPage(),
                              )),
                              icon: const Icon(Icons.auto_stories_outlined),
                              label: const Text('تعلمي ودوراتي'),
                            ),
                          ],
                          const SizedBox(height: 24),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _changePassword,
                            icon: const Icon(Icons.password_outlined),
                            label: const Text('تغيير كلمة المرور'),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const AccountSessionsPage(),
                              ),
                            ),
                            icon: const Icon(Icons.devices_outlined),
                            label: const Text('إدارة جلسات وأجهزة الحساب'),
                          ),
                          if (_notice != null) ...[
                            const SizedBox(height: 12),
                            Text(_notice!),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ],
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _logout,
                            icon: const Icon(Icons.logout),
                            label: const Text('تسجيل الخروج'),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('تسجيل الدخول', style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 8),
                          Text(
                            _registerMode
                                ? 'أنشئ حساباً جديداً أو استخدم حسابك الحالي للانضمام إلى أكاديمية أخرى.'
                                : 'استخدم بريدك الإلكتروني وكلمة المرور للوصول إلى حسابك.',
                          ),
                          const SizedBox(height: 24),
                          if (_registerMode) ...[
                            TextField(
                              controller: _academyId,
                              decoration: const InputDecoration(
                                labelText: 'معرّف الأكاديمية',
                                border: OutlineInputBorder(),
                                prefixIcon: Icon(Icons.school_outlined),
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              controller: _referralCode,
                              textCapitalization: TextCapitalization.none,
                              decoration: const InputDecoration(
                                labelText: 'رمز إحالة المدرس أو صانع المحتوى (اختياري)',
                                helperText: 'أدخل الرمز الذي شاركه معك المدرس.',
                                border: OutlineInputBorder(),
                                prefixIcon: Icon(Icons.card_giftcard_outlined),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.username, AutofillHints.email],
                            decoration: const InputDecoration(
                              labelText: 'البريد الإلكتروني',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.email_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _password,
                            obscureText: true,
                            autofillHints: const [AutofillHints.password],
                            onSubmitted: (_) => _registerMode ? _register() : _login(),
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.lock_outline),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _busy ? null : (_registerMode ? _register : _login),
                            child: _busy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Text(_registerMode ? 'إنشاء الحساب' : 'دخول'),
                          ),
                          if (!_registerMode) ...[
                            TextButton(
                              onPressed: _busy ? null : _forgotPassword,
                              child: const Text('نسيت كلمة المرور؟ إعادة تعيينها'),
                            ),
                            TextButton(
                              onPressed: _busy ? null : _confirmEmail,
                              child: const Text('تأكيد البريد الإلكتروني أو إعادة إرسال الرمز'),
                            ),
                          ],
                          TextButton(
                            onPressed: _busy ? null : () => setState(() {
                              _registerMode = !_registerMode;
                              _error = null;
                              _notice = null;
                            }),
                            child: Text(_registerMode ? 'لدي حساب بالفعل — تسجيل الدخول' : 'إنشاء حساب أو الانضمام لأكاديمية'),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
}


class AccountSessionsPage extends StatefulWidget {
  const AccountSessionsPage({super.key});

  @override
  State<AccountSessionsPage> createState() => _AccountSessionsPageState();
}

class _AccountSessionsPageState extends State<AccountSessionsPage> {
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _sessions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _accessToken() async {
    var token = await _tokenStorage.read(key: 'access_token');
    if (token != null && token.isNotEmpty) {
      try {
        final parts = token.split('.');
        if (parts.length == 3) {
          final payload = jsonDecode(
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
          ) as Map;
          final expiry = payload['exp'];
          if (expiry is num
              && DateTime.fromMillisecondsSinceEpoch(expiry.toInt() * 1000)
                  .isBefore(DateTime.now().add(const Duration(seconds: 30)))) {
            token = null;
          }
        }
      } catch (_) {
        token = null;
      }
    }
    if (token == null || token.isEmpty) {
      token = await _refreshAccessToken();
    }
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    return token;
  }

  Future<String?> _refreshAccessToken() async {
    final refresh = await _tokenStorage.read(key: 'refresh_token');
    if (refresh == null || refresh.isEmpty) return null;
    final response = await http.post(
      Uri.parse('$apiBaseUrl/api/v1/auth/refresh'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'refreshToken': refresh}),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return null;
    final data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    final access = data['accessToken'] as String?;
    final replacement = data['refreshToken'] as String?;
    if (access == null || replacement == null) return null;
    await _tokenStorage.write(key: 'access_token', value: access);
    await _tokenStorage.write(key: 'refresh_token', value: replacement);
    return access;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _accessToken();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/sessions'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل الجلسات (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      if (mounted) {
        setState(() => _sessions = decoded
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList());
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke(String id) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _accessToken();
      final response = await http.delete(
        Uri.parse('$apiBaseUrl/api/v1/auth/sessions/$id'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 204) {
        throw Exception('تعذر إلغاء الجلسة (HTTP ${response.statusCode})');
      }
      await _loadAfterAction();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeOthers() async {
    if (_busy) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إنهاء الجلسات الأخرى؟'),
        content: const Text('سيتم تسجيل الخروج من بقية الأجهزة مع الإبقاء على هذه الجلسة الحالية.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنهاء الجلسات الأخرى')),
        ],
      ),
    );
    if (accepted != true) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _accessToken();
      final refresh = await _tokenStorage.read(key: 'refresh_token');
      if (refresh == null) throw Exception('رمز الجلسة الحالية غير متاح.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/sessions/revoke-others'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'refreshToken': refresh}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('تعذر إنهاء الجلسات الأخرى (HTTP ${response.statusCode})');
      }
      await _loadAfterAction();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إنهاء الجلسات الأخرى بنجاح')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterAction() async {
    final token = await _accessToken();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/auth/sessions'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحديث قائمة الجلسات.');
    final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    if (mounted) {
      setState(() => _sessions = decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList());
    }
  }

  String _dateLabel(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'غير معروف';
    final local = parsed.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('جلسات وأجهزة الحساب'),
        actions: [
          IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text('تُعلَّم الجلسة الحالية ولا يمكن إلغاؤها من هذه الشاشة؛ يمكنك إنهاء بقية الجلسات عن بُعد.'),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _busy || _sessions.length < 2 ? null : _revokeOthers,
                icon: const Icon(Icons.logout),
                label: const Text('إنهاء جميع الجلسات الأخرى'),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              if (!_busy && _sessions.isEmpty) ...[
                const SizedBox(height: 24),
                const Center(child: Text('لا توجد جلسات نشطة مسجلة.')),
              ],
              ..._sessions.map((session) {
                final id = session['id']?.toString() ?? '';
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.devices_outlined),
                    title: Text(session['isCurrent'] == true
                        ? 'هذه الجلسة الحالية'
                        : 'جلسة دخول نشطة'),
                    subtitle: Text(
                      'بدأت: ${_dateLabel(session['createdAt'])}\\n'
                      'تنتهي: ${_dateLabel(session['expiresAt'])}',
                    ),
                    isThreeLine: true,
                    trailing: session['isCurrent'] == true
                        ? const Icon(Icons.check_circle_outline)
                        : IconButton(
                            tooltip: 'إلغاء هذه الجلسة',
                            onPressed: _busy || id.isEmpty ? null : () => _revoke(id),
                            icon: const Icon(Icons.delete_outline),
                          ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    ),
  );
}


class CreatorContentReviewPage extends StatefulWidget {
  const CreatorContentReviewPage({super.key});
  @override
  State<CreatorContentReviewPage> createState()=>_CreatorContentReviewPageState();
}

class _CreatorContentReviewPageState extends State<CreatorContentReviewPage>{
  bool _busy=false;
  String? _error;
  List<Map<String,dynamic>> _courses=[];
  List<Map<String,dynamic>> _playlists=[];
  List<Map<String,dynamic>> _channels=[];

  @override
  void initState(){super.initState();_load();}

  Future<String> _authToken() async{
    final token=await _tokenStorage.read(key:'access_token');
    if(token==null||token.isEmpty)throw Exception('سجّل الدخول بحساب المدير العام.');
    return token;
  }

  Future<void> _load() async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final token=await _authToken();
      final headers={'Authorization':'Bearer $token'};
      final responses=await Future.wait([
        http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-courses/submissions'),headers:headers)
            .timeout(const Duration(seconds:20)),
        http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-playlists/submissions'),headers:headers)
            .timeout(const Duration(seconds:20)),
        http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-youtube-channels/submissions'),headers:headers)
            .timeout(const Duration(seconds:20)),
      ]);
      final courseData=jsonDecode(utf8.decode(responses[0].bodyBytes));
      final playlistData=jsonDecode(utf8.decode(responses[1].bodyBytes));
      final channelData=jsonDecode(utf8.decode(responses[2].bodyBytes));
      if(responses.any((response)=>response.statusCode!=200)){
        final failedIndex=responses.indexWhere((response)=>response.statusCode!=200);
        final failed=failedIndex==0?courseData:failedIndex==1?playlistData:channelData;
        throw Exception(failed is Map?failed['code']??failed['title']:'تعذر تحميل طلبات المراجعة');
      }
      if(mounted)setState((){
        _courses=(courseData as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
        _playlists=(playlistData as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
        _channels=(channelData as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      });
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Future<void> _showCourseContent(Map<String,dynamic> course) async{
    if(_busy)return;
    setState(()=>_busy=true);
    List<Map<String,dynamic>> levels=[];
    try{
      final token=await _authToken();
      final id=course['id']?.toString()??'';
      if(id.isEmpty)throw Exception('معرّف الدورة غير صالح.');
      final response=await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/creator-courses/$id/levels'),
        headers:{'Authorization':'Bearer $token'},
      ).timeout(const Duration(seconds:20));
      final decoded=response.bodyBytes.isEmpty?null:jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200){
        throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر تحميل محتوى الدورة');
      }
      if(decoded is! List)throw Exception('استجابة مستويات الدورة غير صحيحة.');
      levels=decoded.whereType<Map>().map((item)=>Map<String,dynamic>.from(item)).toList();
    }catch(error){
      if(mounted)setState(()=>_error=error.toString().replaceFirst('Exception: ',''));
      return;
    }finally{
      if(mounted)setState(()=>_busy=false);
    }
    if(!mounted)return;

    String localized(dynamic value){
      if(value is Map){
        final preferred=value['ar']??value['en'];
        if(preferred!=null)return preferred.toString();
        for(final entry in value.values){
          if(entry!=null&&entry.toString().trim().isNotEmpty)return entry.toString();
        }
        return '';
      }
      return value?.toString()??'';
    }

    Widget lessonTile(Map<String,dynamic> lesson){
      final content=lesson['content'] is Map
          ? Map<String,dynamic>.from(lesson['content'] as Map)
          : <String,dynamic>{};
      final blocks=content['blocks'] is List?content['blocks'] as List:[];
      return ExpansionTile(
        title:Text(localized(lesson['title']).isEmpty?'درس':localized(lesson['title'])),
        subtitle:Text('الكتل التعليمية: ${blocks.length} • الحالة: ${lesson['status']??'—'}'),
        children:blocks.whereType<Map>().map((raw){
          final block=Map<String,dynamic>.from(raw);
          final type=block['type']?.toString()??'content';
          final body=localized(block['text']).isNotEmpty
              ?localized(block['text'])
              :block['code']?.toString()??block['assetId']?.toString()??'';
          return ListTile(
            dense:true,
            leading:const Icon(Icons.article_outlined),
            title:Text(type),
            subtitle:body.isEmpty?null:Text(body,maxLines:5,overflow:TextOverflow.ellipsis),
          );
        }).toList(),
      );
    }

    Widget unitTile(Map<String,dynamic> unit){
      final lessons=unit['lessons'] is List?unit['lessons'] as List:[];
      return ExpansionTile(
        title:Text(localized(unit['title']).isEmpty?'وحدة تعليمية':localized(unit['title'])),
        subtitle:Text('الدروس: ${lessons.length}'),
        children:lessons.whereType<Map>()
            .map((lesson)=>lessonTile(Map<String,dynamic>.from(lesson))).toList(),
      );
    }

    await showDialog<void>(
      context:context,
      builder:(dialogContext)=>Directionality(
        textDirection:TextDirection.rtl,
        child:AlertDialog(
          title:Text('محتوى الدورة: ${course['title']??'دورة تعليمية'}'),
          content:SizedBox(
            width:640,
            child:SingleChildScrollView(
              child:levels.isEmpty
                  ?const Text('لا توجد مستويات مرفقة بهذه الدورة.')
                  :Column(
                      mainAxisSize:MainAxisSize.min,
                      children:levels.map((level){
                        final units=level['units'] is List?level['units'] as List:[];
                        return Card(
                          child:ExpansionTile(
                            title:Text(localized(level['title']).isEmpty?'مستوى تعليمي':localized(level['title'])),
                            subtitle:Text('الوحدات: ${units.length} • الحالة: ${level['status']??'—'}'),
                            children:units.whereType<Map>()
                                .map((unit)=>unitTile(Map<String,dynamic>.from(unit))).toList(),
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPlaylistItems(Map<String,dynamic> playlist) async{
    if(_busy)return;
    setState(()=>_busy=true);
    List<Map<String,dynamic>> items=[];
    try{
      final token=await _authToken();
      final id=playlist['id']?.toString()??'';
      if(id.isEmpty)throw Exception('معرّف قائمة التشغيل غير صالح.');
      final response=await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/creator-playlists/$id/items'),
        headers:{'Authorization':'Bearer $token'},
      ).timeout(const Duration(seconds:20));
      final decoded=response.bodyBytes.isEmpty?null:jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200){
        throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر تحميل عناصر القائمة');
      }
      if(decoded is! List)throw Exception('استجابة عناصر القائمة غير صحيحة.');
      items=decoded.whereType<Map>().map((item)=>Map<String,dynamic>.from(item)).toList();
    }catch(error){
      if(mounted)setState(()=>_error=error.toString().replaceFirst('Exception: ',''));
      return;
    }finally{
      if(mounted)setState(()=>_busy=false);
    }
    if(!mounted)return;
    await showDialog<void>(
      context:context,
      builder:(dialogContext)=>Directionality(
        textDirection:TextDirection.rtl,
        child:AlertDialog(
          title:Text('مراجعة دروس القائمة: ${playlist['title']??'قائمة YouTube'}'),
          content:SizedBox(
            width:560,
            child:items.isEmpty
                ?const Text('لم يضف المدرّس فيديوهات منفردة إلى هذه القائمة بعد.')
                :ListView.separated(
                    shrinkWrap:true,
                    itemCount:items.length,
                    separatorBuilder:(_,__)=>const Divider(),
                    itemBuilder:(context,index){
                      final item=items[index];
                      return ListTile(
                        leading:CircleAvatar(child:Text('${index+1}')),
                        title:Text(item['title']?.toString()??'فيديو تعليمي'),
                        subtitle:Column(
                          crossAxisAlignment:CrossAxisAlignment.start,
                          children:[
                            if((item['description']?.toString()??'').isNotEmpty)
                              Text(item['description'].toString()),
                            SelectableText(item['canonicalUrl']?.toString()??''),
                            Text('معرّف الفيديو: ${item['externalVideoId']??'—'}'),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(dialogContext),
              child:const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _review(String kind,Map<String,dynamic> item,String status) async{
    if(_busy)return;
    final title = item['title']?.toString()
        ?? item['channelTitle']?.toString()
        ?? (kind=='course'?'الدورة التعليمية':kind=='playlist'?'قائمة YouTube':'قناة YouTube');
    final action = status=='published'?'نشر'
        :status=='suspended'?'رفض أو تعليق'
        :status=='verified'?'تأكيد ملكية':'رفض التحقق';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext)=>Directionality(
        textDirection:TextDirection.rtl,
        child:AlertDialog(
          title:Text('تأكيد الإجراء: $action'),
          content:Text('هل تريد تنفيذ "$action" على "$title"؟'),
          actions:[
            TextButton(
              onPressed:()=>Navigator.pop(dialogContext,false),
              child:const Text('إلغاء'),
            ),
            FilledButton(
              onPressed:()=>Navigator.pop(dialogContext,true),
              child:Text('تأكيد $action'),
            ),
          ],
        ),
      ),
    );
    if(confirmed!=true||!mounted)return;
    setState(()=>_busy=true);
    try{
      final token=await _authToken();
      final id=item['id'].toString();
      final path=kind=='course'
          ? '/api/v1/admin/creator-courses/$id/review'
          : kind=='playlist'
              ? '/api/v1/admin/creator-playlists/$id/review'
              : '/api/v1/admin/creator-youtube-channels/$id/review';
      final response=await http.post(Uri.parse('$apiBaseUrl$path'),
        headers:{'Authorization':'Bearer $token','Content-Type':'application/json'},
        body:jsonEncode({'status':status})).timeout(const Duration(seconds:20));
      final decoded=response.body.isEmpty?{}:jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200){
        throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر حفظ قرار المراجعة');
      }
      if(mounted)setState((){
        if(kind=='course'){
          _courses.removeWhere((entry)=>entry['id'].toString()==id);
        }else if(kind=='playlist'){
          _playlists.removeWhere((entry)=>entry['id'].toString()==id);
        }else{
          _channels.removeWhere((entry)=>entry['id'].toString()==id);
        }
      });
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Widget _reviewActions(String kind,Map<String,dynamic> item)=>Wrap(
    spacing:8,
    children:[
      FilledButton.icon(
        onPressed:_busy?null:()=>_review(kind,item,'published'),
        icon:const Icon(Icons.publish_outlined),
        label:const Text('نشر'),
      ),
      OutlinedButton.icon(
        onPressed:_busy?null:()=>_review(kind,item,'suspended'),
        icon:const Icon(Icons.block_outlined),
        label:const Text('رفض / تعليق'),
      ),
    ],
  );

  Widget _channelActions(Map<String,dynamic> channel)=>Wrap(
    spacing:8,
    children:[
      FilledButton.icon(
        onPressed:_busy?null:()=>_review('channel',channel,'verified'),
        icon:const Icon(Icons.verified_outlined),
        label:const Text('تأكيد ملكية القناة'),
      ),
      OutlinedButton.icon(
        onPressed:_busy?null:()=>_review('channel',channel,'rejected'),
        icon:const Icon(Icons.block_outlined),
        label:const Text('رفض التحقق'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مراجعة المحتوى المستقل'),
        actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        Text('قنوات YouTube بانتظار التحقق',style:Theme.of(context).textTheme.titleLarge),
        if(!_busy&&_channels.isEmpty)const Padding(
          padding:EdgeInsets.symmetric(vertical:12),child:Text('لا توجد قنوات بانتظار التحقق.')),
        for(final channel in _channels)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(channel['channelTitle']?.toString()??'قناة YouTube',
              style:Theme.of(context).textTheme.titleMedium),
            Text('معرّف القناة: '+(channel['externalChannelId']?.toString()??'—')),
            SelectableText(channel['channelUrl']?.toString()??''),
            Text('مساحة المدرس: '+(channel['creatorProfileId']?.toString()??'—')),
            const SizedBox(height:8),
            _channelActions(channel),
          ]),
        )),
        const Divider(height:32),
        Text('الدورات المرسلة للمراجعة',style:Theme.of(context).textTheme.titleLarge),
        if(!_busy&&_courses.isEmpty)const Padding(
          padding:EdgeInsets.symmetric(vertical:12),child:Text('لا توجد دورات معلقة.')),
        for(final course in _courses)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(course['title']?.toString()??'دورة تعليمية',
              style:Theme.of(context).textTheme.titleMedium),
            Text('معرّف الدورة: '+(course['id']?.toString()??'—')),
            Text('مساحة المدرس: '+(course['creatorWorkspaceId']?.toString()??'—')),
            Text('اللغة: '+(course['languageCode']?.toString()??'—')+
              ' • الإصدار: '+(course['version']?.toString()??'1')),
            const SizedBox(height:8),
            OutlinedButton.icon(
              onPressed:_busy?null:()=>_showCourseContent(course),
              icon:const Icon(Icons.menu_book_outlined),
              label:const Text('معاينة المستويات والدروس'),
            ),
            _reviewActions('course',course),
          ]),
        )),
        const Divider(height:32),
        Text('قوائم YouTube المرسلة للمراجعة',style:Theme.of(context).textTheme.titleLarge),
        if(!_busy&&_playlists.isEmpty)const Padding(
          padding:EdgeInsets.symmetric(vertical:12),child:Text('لا توجد قوائم معلقة.')),
        for(final playlist in _playlists)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(playlist['title']?.toString()??'قائمة تعليمية',
              style:Theme.of(context).textTheme.titleMedium),
            Text('رابط المصدر: '+(playlist['sourceUrl']?.toString()??'—')),
            Text('مساحة المدرس: '+(playlist['creatorWorkspaceId']?.toString()??'—')),
            const SizedBox(height:8),
            OutlinedButton.icon(
              onPressed:_busy?null:()=>_showPlaylistItems(playlist),
              icon:const Icon(Icons.playlist_play_outlined),
              label:const Text('معاينة فيديوهات القائمة'),
            ),
            _reviewActions('playlist',playlist),
          ]),
        )),
      ]),
    ),
  );
}

class CreatorWorkspaceReviewPage extends StatefulWidget {
  const CreatorWorkspaceReviewPage({super.key});
  @override
  State<CreatorWorkspaceReviewPage> createState()=>_CreatorWorkspaceReviewPageState();
}
class _CreatorWorkspaceReviewPageState extends State<CreatorWorkspaceReviewPage>{
  bool _busy=false;
  String? _error;
  List<Map<String,dynamic>> _items=[];
  @override void initState(){super.initState();_load();}
  Future<String?> _token() async=>_tokenStorage.read(key:'access_token');
  Future<void> _load() async{
    setState(()=>_busy=true);
    try{
      final token=await _token();
      if(token==null)throw Exception('سجّل الدخول بحساب المدير العام.');
      final response=await http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-workspaces/submissions'),
        headers:{'Authorization':'Bearer $token'}).timeout(const Duration(seconds:15));
      final decoded=jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200)throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر تحميل الطلبات');
      if(mounted)setState(()=>_items=(decoded as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _review(Map<String,dynamic> item,String status) async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final token=await _token();
      if(token==null)throw Exception('انتهت جلسة الدخول.');
      final id=item['id'].toString();
      final response=await http.post(Uri.parse('$apiBaseUrl/api/v1/admin/creator-workspaces/$id/review'),
        headers:{'Authorization':'Bearer $token','Content-Type':'application/json'},
        body:jsonEncode({'status':status})).timeout(const Duration(seconds:15));
      final decoded=response.body.isEmpty?{}:jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200)throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر تحديث الطلب');
      await _load();
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مراجعة طلبات المدرسين'),
        actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(!_busy&&_items.isEmpty)const Center(child:Padding(
          padding:EdgeInsets.all(24),child:Text('لا توجد طلبات معلقة للمراجعة.'))),
        for(final item in _items)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(item['publicSlug']?.toString()??'مساحة مدرس',
              style:Theme.of(context).textTheme.titleLarge),
            Text('معرّف صاحب الطلب: '+(item['userId']?.toString()??'—')),
            Text('أنواع النشاط: '+((item['creatorTypes'] as List? ?? const []).join('، '))),
            Text('تاريخ الطلب: '+(item['createdAt']?.toString()??'—')),
            const SizedBox(height:10),
            Wrap(spacing:8,children:[
              FilledButton.icon(onPressed:_busy?null:()=>_review(item,'active'),
                icon:const Icon(Icons.check_circle_outline),label:const Text('قبول وتفعيل')),
              OutlinedButton.icon(onPressed:_busy?null:()=>_review(item,'suspended'),
                icon:const Icon(Icons.block_outlined),label:const Text('رفض / تعليق')),
            ]),
          ]),
        )),
      ]),
    ));
}

class _CreatorQuestionDraft {
  final prompt = TextEditingController();
  final options = TextEditingController();
  final correctAnswers = TextEditingController();
  final points = TextEditingController(text: '1');
  String type = 'single_choice';

  void dispose() {
    prompt.dispose();
    options.dispose();
    correctAnswers.dispose();
    points.dispose();
  }
}

class _CreatorLessonBlockDraft {
  final content = TextEditingController();
  final contentEn = TextEditingController();
  String type = 'text';

  void dispose() {
    content.dispose();
    contentEn.dispose();
  }
}

class CreatorEarningsPage extends StatefulWidget {
  const CreatorEarningsPage({super.key});

  @override
  State<CreatorEarningsPage> createState() => _CreatorEarningsPageState();
}

class _CreatorEarningsPageState extends State<CreatorEarningsPage> {
  final _currency = TextEditingController(text: 'USD');
  final _amountMinor = TextEditingController();
  final _provider = TextEditingController(text: 'sandbox');
  final _destinationReference = TextEditingController();
  bool _busy = false;
  int? _availableMinor;
  int _pendingMinor = 0;
  int _heldMinor = 0;
  int _reservedMinor = 0;
  int _reversedMinor = 0;
  int _paidOutMinor = 0;
  List<Map<String, dynamic>> _ledger = [];
  List<Map<String, dynamic>> _payoutRequests = [];
  int _payoutPage = 1;
  int _payoutTotalCount = 0;
  static const int _payoutPageSize = 25;
  final _ledgerFrom = TextEditingController();
  final _ledgerTo = TextEditingController();
  int _ledgerPage = 1;
  int _ledgerTotalCount = 0;
  static const int _ledgerPageSize = 25;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBalance();
  }

  @override
  void dispose() {
    _currency.dispose();
    _amountMinor.dispose();
    _provider.dispose();
    _destinationReference.dispose();
    _ledgerFrom.dispose();
    _ledgerTo.dispose();
    super.dispose();
  }

  Future<String> _accessToken() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _exportCreatorStatementCsv() async {
    if (_ledger.isEmpty && _payoutRequests.isEmpty) {
      setState(() => _error = 'لا توجد بيانات لتصديرها.');
      return;
    }
    String cell(dynamic value) {
      final text = value?.toString() ?? '';
      return '"${text.replaceAll('"', '""')}"';
    }
    final rows = <List<dynamic>>[
      ['record_type', 'record_id', 'currency', 'amount_minor', 'status', 'provider', 'created_at', 'transaction_id'],
      ..._ledger.map((entry) => [
        'earning', entry['id'], entry['currencyCode'], entry['creatorAmountMinor'],
        entry['status'], '', entry['createdAt'], entry['transactionId'],
      ]),
      ..._payoutRequests.map((payout) => [
        'payout', payout['id'], payout['currencyCode'], payout['amountMinor'],
        payout['status'], payout['payoutProvider'], payout['createdAt'], '',
      ]),
    ];
    final csv = '\uFEFF${rows.map((row) => row.map(cell).join(',')).join('\r\n')}';
    await Clipboard.setData(ClipboardData(text: csv));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم نسخ كشف الحساب: ${_ledger.length} قيد أرباح و${_payoutRequests.length} طلب سحب.')),
    );
  }

  Widget _summaryLine(String label, int amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text('$amount ${_currency.text.trim().toUpperCase()}'),
      ],
    ),
  );

  Future<void> _loadBalance() async {
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _accessToken();
      final currency = _currency.text.trim().toUpperCase();
      final uri = Uri.parse('$apiBaseUrl/api/v1/creator/earnings/balance')
          .replace(queryParameters: {'currencyCode': currency});
      final response = await http.get(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() {
        _availableMinor = (decoded['spendableMinor'] as num?)?.toInt() ?? 0;
        _pendingMinor = (decoded['pendingMinor'] as num?)?.toInt() ?? 0;
        _heldMinor = (decoded['heldMinor'] as num?)?.toInt() ?? 0;
        _reservedMinor = (decoded['reservedMinor'] as num?)?.toInt() ?? 0;
        _reversedMinor = (decoded['reversedMinor'] as num?)?.toInt() ?? 0;
        _paidOutMinor = (decoded['paidOutMinor'] as num?)?.toInt() ?? 0;
      });
      await _loadLedger(token, currency, page: 1);
      await _loadPayoutRequests(token);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadLedger(String token, String currency, {int? page}) async {
    final fromText = _ledgerFrom.text.trim();
    final toText = _ledgerTo.text.trim();
    final fromDate = fromText.isEmpty ? null : DateTime.tryParse(fromText);
    final toDate = toText.isEmpty ? null : DateTime.tryParse(toText);
    if ((fromText.isNotEmpty && fromDate == null) || (toText.isNotEmpty && toDate == null)) {
      throw Exception('أدخل تاريخ البداية والنهاية بصيغة ISO-8601.');
    }
    if (fromDate != null && toDate != null &&
        (fromDate.toUtc().isAfter(toDate.toUtc()) ||
         toDate.toUtc().difference(fromDate.toUtc()) > const Duration(days: 366))) {
      throw Exception('نطاق التاريخ غير صحيح أو يتجاوز 366 يوماً.');
    }
    final requestedPage = page ?? _ledgerPage;
    final query = <String, String>{
      'currencyCode': currency,
      'page': '$requestedPage',
      'pageSize': '$_ledgerPageSize',
      if (fromDate != null) 'createdFrom': fromDate.toUtc().toIso8601String(),
      if (toDate != null) 'createdTo': toDate.toUtc().toIso8601String(),
    };
    final uri = Uri.parse('$apiBaseUrl/api/v1/creator/earnings/ledger')
        .replace(queryParameters: query);
    final response = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
    }).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(decoded is Map
          ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
          : 'HTTP ${response.statusCode}');
    }
    final data = Map<String, dynamic>.from(decoded as Map);
    if (mounted) setState(() {
      _ledger = (data['items'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      _ledgerPage = (data['page'] as num?)?.toInt() ?? requestedPage;
      _ledgerTotalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
    });
  }

  Future<void> _changeLedgerPage(int page) async {
    if (_busy || page < 1 || page > ((_ledgerTotalCount + _ledgerPageSize - 1) ~/ _ledgerPageSize)) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _loadLedger(await _accessToken(), _currency.text.trim().toUpperCase(), page: page);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyLedgerDateFilter() async {
    setState(() { _busy = true; _error = null; });
    try {
      await _loadLedger(await _accessToken(), _currency.text.trim().toUpperCase(), page: 1);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadPayoutRequests(String token, {int? page}) async {
    final requestedPage = page ?? _payoutPage;
    final uri = Uri.parse('$apiBaseUrl/api/v1/creator/payouts')
        .replace(queryParameters: {
          'page': '$requestedPage',
          'pageSize': '$_payoutPageSize',
        });
    final response = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
    }).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(decoded is Map
          ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
          : 'HTTP ${response.statusCode}');
    }
    final data = Map<String, dynamic>.from(decoded as Map);
    if (mounted) setState(() {
      _payoutRequests = (data['items'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      _payoutPage = (data['page'] as num?)?.toInt() ?? requestedPage;
      _payoutTotalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
    });
  }

  Future<void> _changePayoutPage(int page) async {
    if (_busy || page < 1 || page > ((_payoutTotalCount + _payoutPageSize - 1) ~/ _payoutPageSize)) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _loadPayoutRequests(await _accessToken(), page: page);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelPayout(String payoutId) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _accessToken();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/payouts/$payoutId/cancel'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      await _loadPayoutRequests(token);
      await _loadBalance();
      if (mounted) setState(() => _message = 'تم إلغاء طلب السحب وإعادة المبلغ المحجوز إلى الرصيد المتاح.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestPayout() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final amount = int.tryParse(_amountMinor.text.trim());
      final currency = _currency.text.trim().toUpperCase();
      final destination = _destinationReference.text.trim();
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
        throw Exception('أدخل رمز عملة صحيحاً من ثلاثة أحرف.');
      }
      if (amount == null || amount <= 0) {
        throw Exception('أدخل مبلغاً موجباً بأصغر وحدة للعملة.');
      }
      if (destination.isEmpty || destination.length > 200) {
        throw Exception('أدخل مرجع وجهة الدفع لدى مزود الخدمة، وليس رقم حسابك المصرفي.');
      }
      final token = await _accessToken();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/payouts'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'currencyCode': currency,
          'amountMinor': amount,
          'payoutProvider': _provider.text.trim(),
          'destinationReference': destination,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم إرسال طلب السحب للمراجعة. الحالة: ${decoded['status'] ?? 'pending'}');
      await _loadBalance();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label,
          {TextInputType keyboard = TextInputType.text}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          keyboardType: keyboard,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('الأرباح وطلبات السحب'),
        actions: [
          IconButton(
            tooltip: 'تحديث الرصيد',
            onPressed: _busy ? null : _loadBalance,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('الرصيد القابل للسحب', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    _availableMinor == null
                        ? '—'
                        : '${_availableMinor} ${_currency.text.trim().toUpperCase()} (بوحدات العملة الصغرى)',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'يعرض هذا الرصيد الأرباح المتاحة بعد خصم طلبات السحب النشطة قيد المراجعة أو الموافقة أو المعالجة. لا تُعد هذه القيمة تأكيداً على تحويل الأموال.',
                  ),
                  const Divider(height: 24),
                  _summaryLine('أرباح قيد التسوية', _pendingMinor),
                  _summaryLine('أرباح محجوزة', _heldMinor),
                  _summaryLine('طلبات سحب نشطة', _reservedMinor),
                  _summaryLine('أرباح معكوسة', _reversedMinor),
                  _summaryLine('تحويلات مؤكدة مسجلة', _paidOutMinor),
                  if (_busy) const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy || (_ledger.isEmpty && _payoutRequests.isEmpty)
                ? null : _exportCreatorStatementCsv,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('تصدير كشف الحساب CSV (البيانات المحملة)'),
          ),
          const SizedBox(height: 16),
          Text('سجل الأرباح والعمولات', style: Theme.of(context).textTheme.titleLarge),
          const Text('جميع المبالغ معروضة بأصغر وحدة للعملة، مثل السنت أو القرش.'),
          const SizedBox(height: 8),
          TextField(
            controller: _ledgerFrom,
            decoration: const InputDecoration(
              labelText: 'من تاريخ (ISO-8601)',
              hintText: '2026-01-01T00:00:00Z',
            ),
          ),
          TextField(
            controller: _ledgerTo,
            decoration: const InputDecoration(
              labelText: 'إلى تاريخ (ISO-8601، غير شامل)',
              hintText: '2026-12-31T00:00:00Z',
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _applyLedgerDateFilter,
              icon: const Icon(Icons.filter_alt_outlined),
              label: const Text('تطبيق فترة كشف الحساب'),
            ),
          ),
          Text('السجلات: $_ledgerTotalCount • الصفحة $_ledgerPage من ${((_ledgerTotalCount + _ledgerPageSize - 1) ~/ _ledgerPageSize).clamp(1, 999999)}'),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: _busy || _ledgerPage <= 1 ? null : () => _changeLedgerPage(_ledgerPage - 1),
                icon: const Icon(Icons.chevron_right),
                label: const Text('الأحدث'),
              ),
              TextButton.icon(
                onPressed: _busy || _ledgerPage * _ledgerPageSize >= _ledgerTotalCount
                    ? null : () => _changeLedgerPage(_ledgerPage + 1),
                icon: const Icon(Icons.chevron_left),
                label: const Text('الأقدم'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_ledger.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('لا توجد قيود أرباح مسجلة بهذه العملة حتى الآن.'),
              ),
            ),
          for (final entry in _ledger)
            Card(
              child: ListTile(
                title: Text(
                  '${entry['status'] == 'reversed' ? '−' : '+'}${entry['creatorAmountMinor']} ${entry['currencyCode']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'الإجمالي: ${entry['grossAmountMinor']} • عمولة المنصة: ${entry['platformAmountMinor']} • الحالة: ${entry['status']}\n'
                  'تاريخ التسجيل: ${entry['createdAt']}',
                ),
                isThreeLine: true,
              ),
            ),
          const SizedBox(height: 16),
          Text('سجل طلبات السحب', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_payoutRequests.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('لم ترسل طلبات سحب حتى الآن.'),
              ),
            ),
          for (final payout in _payoutRequests)
            Card(
              child: ListTile(
                title: Text(
                  '${payout['amountMinor']} ${payout['currencyCode']} • ${payout['status']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'مزود الدفع: ${payout['payoutProvider']}\n'
                  'تاريخ الطلب: ${payout['createdAt']}'
                  '${payout['providerPayoutReference'] == null ? '' : '\\nمرجع التحويل: ${payout['providerPayoutReference']}'}',
                ),
                isThreeLine: true,
                trailing: ['requested', 'under_review', 'approved'].contains(payout['status'])
                    ? TextButton(
                        onPressed: _busy
                            ? null
                            : () => _cancelPayout(payout['id'].toString()),
                        child: const Text('إلغاء الطلب'),
                      )
                    : null,
              ),
            ),
          Text('طلبات السحب: $_payoutTotalCount • الصفحة $_payoutPage من ${((_payoutTotalCount + _payoutPageSize - 1) ~/ _payoutPageSize).clamp(1, 999999)}'),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: _busy || _payoutPage <= 1 ? null : () => _changePayoutPage(_payoutPage - 1),
                icon: const Icon(Icons.chevron_right),
                label: const Text('الأحدث'),
              ),
              TextButton.icon(
                onPressed: _busy || _payoutPage * _payoutPageSize >= _payoutTotalCount
                    ? null : () => _changePayoutPage(_payoutPage + 1),
                icon: const Icon(Icons.chevron_left),
                label: const Text('الأقدم'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('طلب سحب جديد', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          _field(_currency, 'رمز العملة (مثل USD أو TRY)'),
          _field(_amountMinor, 'المبلغ بأصغر وحدة للعملة', keyboard: TextInputType.number),
          _field(_provider, 'مزود الدفع'),
          _field(_destinationReference, 'مرجع وجهة الدفع لدى المزود'),
          const Text(
            'أدخل مرجعاً صادراً عن مزود الدفع فقط. لا تدخل رقم بطاقة أو كلمة مرور أو بيانات مصرفية هنا. إرسال الطلب لا يعني تنفيذ تحويل مالي؛ يخضع الطلب لمراجعة الإدارة وتوفر مزود دفع فعلي.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _requestPayout,
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: const Text('إرسال طلب السحب'),
          ),
          if (_message != null)
            Card(child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_message!),
            )),
        ],
      ),
    ),
  );
}

class CreatorWorkspacePage extends StatefulWidget {
  const CreatorWorkspacePage({super.key});
  @override
  State<CreatorWorkspacePage> createState() => _CreatorWorkspacePageState();
}

class _CreatorWorkspacePageState extends State<CreatorWorkspacePage> {
  final _educatorName = TextEditingController();
  final _educatorBio = TextEditingController();
  final _educatorCountryCode = TextEditingController();
  final _educatorTimeZone = TextEditingController();
  final _educatorLanguages = TextEditingController(text: 'ar,en');
  final _educatorTeachingModes = TextEditingController(text: 'online');
  final _educatorExperienceYears = TextEditingController();
  final _educatorCategories = TextEditingController();
  final _slug = TextEditingController();
  final _courseTitle = TextEditingController();
  final _courseDescription = TextEditingController();
  final _priceCountryCode = TextEditingController();
  final _priceCurrencyCode = TextEditingController();
  final _coursePriceMinor = TextEditingController();
  final _editCourseTitleAr = TextEditingController();
  final _editCourseTitleEn = TextEditingController();
  final _editCourseDescriptionAr = TextEditingController();
  final _editCourseDescriptionEn = TextEditingController();
  final _levelTitle = TextEditingController();
  final _unitTitle = TextEditingController();
  final _unitTitleEn = TextEditingController();
  final _editUnitTitleAr = TextEditingController();
  final _editUnitTitleEn = TextEditingController();
  String? _editingUnitId;
  final _lessonTitle = TextEditingController();
  final _lessonTitleEn = TextEditingController();
  final List<_CreatorLessonBlockDraft> _lessonBlocks = [_CreatorLessonBlockDraft()];
  final _assessmentTitle = TextEditingController();
  final List<_CreatorQuestionDraft> _questionDrafts = [_CreatorQuestionDraft()];
  final _channelId = TextEditingController();
  final _channelTitle = TextEditingController();
  final _channelUrl = TextEditingController();
  final _playlistTitle = TextEditingController();
  final _playlistDescription = TextEditingController();
  final _playlistUrl = TextEditingController();
  final _videoUrl = TextEditingController();
  final _videoTitle = TextEditingController();
  final _videoDescription = TextEditingController();
  final Set<String> _creatorTypes = {
    'independent_teacher',
    'youtube_educator',
  };

  bool _busy = false;
  String? _error;
  String? _selectedCourseId;
  String? _selectedLevelId;
  String? _selectedUnitId;
  String? _editingLessonId;
  String? _selectedPlaylistId;
  Map<String, dynamic>? _workspace;
  List<Map<String, dynamic>> _courses = [];
  List<Map<String, dynamic>> _levels = [];
  List<Map<String, dynamic>> _assessments = [];
  List<Map<String, dynamic>> _channels = [];
  List<Map<String, dynamic>> _playlists = [];
  List<Map<String, dynamic>> _playlistItems = [];
  List<Map<String, dynamic>> _referralCodes = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    for (final controller in [
      _educatorName, _educatorBio, _educatorCountryCode, _educatorTimeZone,
      _educatorLanguages, _educatorTeachingModes, _educatorExperienceYears,
      _educatorCategories, _slug, _courseTitle, _courseDescription,
      _priceCountryCode, _priceCurrencyCode, _coursePriceMinor,
      _editCourseTitleAr, _editCourseTitleEn, _editCourseDescriptionAr, _editCourseDescriptionEn,
      _levelTitle, _unitTitle, _unitTitleEn, _editUnitTitleAr, _editUnitTitleEn, _lessonTitle, _lessonTitleEn, _assessmentTitle, _channelId, _channelTitle,
      _channelUrl, _playlistTitle, _playlistDescription, _playlistUrl,
      _videoUrl, _videoTitle, _videoDescription,
    ]) {
      controller.dispose();
    }
    for (final question in _questionDrafts) {
      question.dispose();
    }
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Set<int> accepted = const {200},
  }) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    final uri = Uri.parse('$apiBaseUrl$path');
    final response = switch (method) {
      'POST' => await http.post(uri, headers: headers,
          body: body == null ? null : jsonEncode(body)),
      'PUT' => await http.put(uri, headers: headers,
          body: body == null ? null : jsonEncode(body)),
      _ => await http.get(uri, headers: headers),
    }.timeout(const Duration(seconds: 20));
    final decoded = response.body.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (!accepted.contains(response.statusCode)) {
      final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
      throw Exception(code?.toString() ??
          ('تعذر تنفيذ الطلب (HTTP ' + response.statusCode.toString() + ')'));
    }
    return decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{'_data': decoded};
  }

  Future<void> _reload() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final workspaceResult = await _request(
        'GET', '/api/v1/creator/workspace', accepted: {200, 404});
      final channelsResult = await _request('GET', '/api/v1/creator/channels');
      final playlistsResult = await _request('GET', '/api/v1/creator/playlists');
      final workspace = workspaceResult.containsKey('_data') ||
              workspaceResult['code'] == 'workspace_not_found'
          ? null
          : workspaceResult;
      final courseResult = workspace?['status'] == 'active'
          ? await _request('GET', '/api/v1/creator/courses')
          : <String, dynamic>{'_data': <dynamic>[]};
      final referralResult = workspace?['status'] == 'active'
          ? await _request('GET', '/api/v1/creator/referral-codes')
          : <String, dynamic>{'_data': <dynamic>[]};
      if (!mounted) return;
      setState(() {
        _workspace = workspace;
        _channels = (channelsResult['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _playlists = (playlistsResult['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _courses = (courseResult['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _referralCodes = (referralResult['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      });
      if (_selectedPlaylistId != null) {
        await _loadPlaylistItems(_selectedPlaylistId!);
      }
      if (_selectedCourseId != null && workspace?['status'] == 'active') {
        await _loadLevels(_selectedCourseId!);
        await _loadAssessments(_selectedCourseId!);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> _profileCsvValues(String value) => value
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet()
      .toList();

  Future<void> _saveEducatorProfile() => _perform(() async {
    final countryCode = _educatorCountryCode.text.trim().toUpperCase();
    if (countryCode.isNotEmpty &&
        (countryCode.length != 2 || countryCode.codeUnits.any((unit) => unit < 65 || unit > 90))) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    final experienceText = _educatorExperienceYears.text.trim();
    int? experienceYears;
    if (experienceText.isNotEmpty) {
      experienceYears = int.tryParse(experienceText);
      if (experienceYears == null || experienceYears < 0 || experienceYears > 80) {
        throw Exception('أدخل سنوات خبرة صحيحة بين 0 و80.');
      }
    }
    final languages = _profileCsvValues(_educatorLanguages.text)
        .map((value) => value.toLowerCase()).toList();
    final teachingModes = _profileCsvValues(_educatorTeachingModes.text)
        .map((value) => value.toLowerCase()).toList();
    final categoryCodes = _profileCsvValues(_educatorCategories.text)
        .map((value) => value.toLowerCase()).toList();
    if (languages.isEmpty) throw Exception('أدخل لغة واحدة على الأقل.');
    if (teachingModes.isEmpty) throw Exception('أدخل نمط تدريس واحداً على الأقل.');
    await _request('POST', '/api/v1/educator/profile', body: {
      'displayName': _educatorName.text.trim(),
      'biography': _educatorBio.text.trim(),
      'countryCode': countryCode.isEmpty ? null : countryCode,
      'timeZone': _educatorTimeZone.text.trim().isEmpty
          ? null : _educatorTimeZone.text.trim(),
      'languages': languages,
      'teachingModes': teachingModes,
      'experienceYears': experienceYears,
      'publicProfile': true,
      'categoryCodes': categoryCodes,
    }, accepted: {200});
  });
  Future<void> _loadReferralCodes() async {
    final result = await _request('GET', '/api/v1/creator/referral-codes');
    if (mounted) {
      setState(() => _referralCodes = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    }
  }

  Future<void> _createReferralCode() => _perform(() async {
    final slug = _workspace?['publicSlug']?.toString() ?? '';
    await _request('POST', '/api/v1/creator/referral-codes', body: {
      'landingPath': '/creator/$slug',
    }, accepted: {201});
    await _loadReferralCodes();
  });

  Future<void> _updateReferralCodeStatus(
      Map<String, dynamic> referral, String status) => _perform(() async {
    final id = referral['id']?.toString();
    if (id == null) throw Exception('رمز الإحالة غير محدد.');
    await _request('PUT', '/api/v1/creator/referral-codes/$id/status',
        body: {'status': status});
    await _loadReferralCodes();
  });

  Future<void> _copyReferralCode(String code) async {
    final shareUri = buildCreatorReferralShareUri(code: code);
    final value = shareUri?.toString() ?? code;
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(
          shareUri == null
              ? 'تم نسخ الرمز. افتح التطبيق من رابط الموقع لإعداد رابط مشاركة.'
              : 'تم نسخ رابط الإحالة. سيفتح التسجيل مع تعبئة الرمز تلقائياً.',
        )),
      );
    }
  }

  Future<void> _createWorkspace() => _perform(() async {
    final result = await _request('POST', '/api/v1/creator/workspace', body: {
      'publicSlug': _slug.text.trim(),
      'creatorTypes': _creatorTypes.toList()..sort(),
    }, accepted: {201});
    if (mounted) setState(() => _workspace = result);
  });

  Future<void> _createCourse() => _perform(() async {
    final title = _courseTitle.text.trim();
    if (title.length < 2) throw Exception('أدخل عنواناً صحيحاً للدورة.');
    var courseId = title.toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_');
    while (courseId.startsWith('_')) {
      courseId = courseId.substring(1);
    }
    while (courseId.endsWith('_')) {
      courseId = courseId.substring(0, courseId.length - 1);
    }
    if (courseId.isEmpty) {
      courseId = 'course_' + DateTime.now().microsecondsSinceEpoch.toString();
    }
    final document = {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': courseId,
      'slug': courseId.replaceAll('_', '-'),
      'title': {'ar': title, 'en': title},
      'description': {
        'ar': _courseDescription.text.trim(),
        'en': _courseDescription.text.trim(),
      },
      'academic': {
        'stage': 'professional',
        'gradeOrYear': null,
        'subjectId': courseId,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'status': 'draft',
      'visibility': 'private',
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {
        'streamingOnly': true, 'allowDownload': false, 'watermark': true,
      },
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
      'contentVersion': 1,
    };
    await _request('POST', '/api/v1/creator/courses',
        body: {'courseDocument': document}, accepted: {201});
    _courseTitle.clear();
    _courseDescription.clear();
    final result = await _request('GET', '/api/v1/creator/courses');
    if (mounted) {
      setState(() => _courses = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  void _loadCourseMetadata(Map<String, dynamic> course) {
    final document = course['courseDocument'] is Map
        ? Map<String, dynamic>.from(course['courseDocument'] as Map)
        : <String, dynamic>{};
    final title = document['title'] is Map ? document['title'] as Map : const {};
    final description = document['description'] is Map
        ? document['description'] as Map : const {};
    _editCourseTitleAr.text = title['ar']?.toString() ?? course['title']?.toString() ?? '';
    _editCourseTitleEn.text = title['en']?.toString() ?? _editCourseTitleAr.text;
    _editCourseDescriptionAr.text = description['ar']?.toString() ?? course['description']?.toString() ?? '';
    _editCourseDescriptionEn.text = description['en']?.toString() ?? _editCourseDescriptionAr.text;
  }

  Future<void> _updateCourseMetadata(Map<String, dynamic> course) =>
      _perform(() async {
    final courseId = course['id']?.toString();
    if (courseId == null) throw Exception('الدورة غير محددة.');
    final titleAr = _editCourseTitleAr.text.trim();
    final titleEn = _editCourseTitleEn.text.trim();
    if (titleAr.length < 2 || titleEn.length < 2) {
      throw Exception('أدخل اسم الدورة بالعربية والإنجليزية.');
    }
    final document = course['courseDocument'] is Map
        ? Map<String, dynamic>.from(jsonDecode(
            jsonEncode(course['courseDocument'])) as Map)
        : <String, dynamic>{};
    if (document.isEmpty) throw Exception('تعذر تحميل مستند الدورة.');
    document['title'] = {'ar': titleAr, 'en': titleEn};
    document['description'] = {
      'ar': _editCourseDescriptionAr.text.trim(),
      'en': _editCourseDescriptionEn.text.trim(),
    };
    await _request('PUT', '/api/v1/creator/courses/$courseId', body: {
      'expectedVersion': (course['version'] as num?)?.toInt() ?? 1,
      'courseDocument': document,
    }, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/courses');
    if (mounted) {
      setState(() => _courses = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _saveCoursePrice() => _perform(() async {
    final courseId = _selectedCourseId;
    if (courseId == null) throw Exception('اختر دورة أولاً.');
    final country = _priceCountryCode.text.trim().toUpperCase();
    final currency = _priceCurrencyCode.text.trim().toUpperCase();
    final amount = int.tryParse(_coursePriceMinor.text.trim());
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(country)) throw Exception('رمز الدولة يجب أن يكون حرفين.');
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) throw Exception('رمز العملة يجب أن يكون ثلاثة أحرف.');
    if (amount == null || amount <= 0) throw Exception('أدخل سعراً موجباً بالوحدات الصغرى.');
    await _request('PUT', '/api/v1/creator/courses/$courseId/prices', body: {
      'countryCode': country, 'currencyCode': currency, 'amountMinor': amount,
    });
  });

  Future<void> _submitCourse(Map<String, dynamic> course) => _perform(() async {
    await _request('POST',
        '/api/v1/creator/courses/' + course['id'].toString() + '/submit',
        body: {}, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/courses');
    if (mounted) {
      setState(() => _courses = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _loadLevels(String courseId) async {
    final result = await _request(
        'GET', '/api/v1/creator/courses/$courseId/levels');
    if (mounted) {
      setState(() => _levels = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  }

  Future<void> _createLevel() => _perform(() async {
    final courseId = _selectedCourseId;
    if (courseId == null) throw Exception('اختر دورة أولاً.');
    final title = _levelTitle.text.trim();
    if (title.length < 2) throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId = 'level_' + DateTime.now().microsecondsSinceEpoch.toString();
    final document = {
      'schemaVersion': '1.0.0',
      'documentType': 'level',
      'id': levelId,
      'courseId': courseId,
      'title': {'ar': title, 'en': title},
      'description': {'ar': '', 'en': ''},
      'units': [{
        'id': 'unit_01',
        'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
        'order': 0,
        'lessons': [],
      }],
      'assessments': [],
      'liveSessions': [],
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    };
    await _request('POST', '/api/v1/creator/courses/$courseId/levels',
        body: {'levelDocument': document}, accepted: {201});
    _levelTitle.clear();
    await _loadLevels(courseId);
  });

  Future<void> _createUnit() => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر دورة ومستوى أولاً.');
    }
    final title = _unitTitle.text.trim();
    final titleEn = _unitTitleEn.text.trim();
    if (title.length < 2 || titleEn.length < 2) {
      throw Exception('أدخل عنوان الوحدة بالعربية والإنجليزية.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    if (units.length >= 100) throw Exception('بلغ المستوى الحد الأقصى للوحدات.');
    final unitId = 'unit_' + DateTime.now().microsecondsSinceEpoch.toString();
    units.add({
      'id': unitId,
      'title': {'ar': title, 'en': titleEn},
      'order': units.length * 1000,
      'lessons': <Map<String, dynamic>>[],
    });
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    _unitTitle.clear();
    _unitTitleEn.clear();
    await _loadLevels(courseId);
    if (mounted) setState(() => _selectedUnitId = unitId);
  });

  Future<void> _loadAssessments(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/assessments');
    if(mounted)setState(()=>_assessments=(result['_data'] as List? ?? const [])
      .whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }

  void _addQuestionDraft()=>setState(()=>_questionDrafts.add(_CreatorQuestionDraft()));

  void _removeQuestionDraft(int index){
    if(_questionDrafts.length<=1)return;
    final removed=_questionDrafts.removeAt(index);
    removed.dispose();
    setState((){});
  }

  Future<void> _createAssessment()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_assessmentTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنوان الاختبار.');
    if(_questionDrafts.isEmpty||_questionDrafts.length>200)throw Exception('أضف سؤالاً واحداً على الأقل.');
    final questions=<Map<String,dynamic>>[];
    for(var index=0;index<_questionDrafts.length;index++){
      final draft=_questionDrafts[index];
      final prompt=draft.prompt.text.trim();
      final points=double.tryParse(draft.points.text.trim())??0;
      if(prompt.isEmpty||points<0)throw Exception('تحقق من نص السؤال ودرجته.');
      final question=<String,dynamic>{
        'id':'question_'+(index+1).toString().padLeft(2,'0'),
        'prompt':{'ar':prompt,'en':prompt},
        'type':draft.type,
        'points':points,
      };
      if(draft.type=='short_answer'){
        final answers=draft.correctAnswers.text.split('\n')
          .map((value)=>value.trim()).where((value)=>value.isNotEmpty).toList();
        if(answers.isEmpty)throw Exception('أدخل إجابة صحيحة واحدة على الأقل للسؤال القصير رقم '+(index+1).toString());
        question['correctTextAnswers']=answers;
      }else{
        final labels=draft.options.text.split('\n')
          .map((value)=>value.trim()).where((value)=>value.isNotEmpty).toList();
        if(labels.length<2||labels.length>10)throw Exception('يجب أن يحتوي سؤال الاختيار على 2 إلى 10 خيارات.');
        final indexes=draft.correctAnswers.text.split(',')
          .map((value)=>int.tryParse(value.trim())).whereType<int>().toList();
        if(indexes.isEmpty||indexes.any((value)=>value<1||value>labels.length)
          ||indexes.toSet().length!=indexes.length
          ||(draft.type=='single_choice'&&indexes.length!=1)){
          throw Exception('حدد أرقام الإجابات الصحيحة بصورة صحيحة للسؤال رقم '+(index+1).toString());
        }
        question['options']=[
          for(var optionIndex=0;optionIndex<labels.length;optionIndex++)
            {'id':'option_'+(optionIndex+1).toString().padLeft(2,'0'),
             'text':{'ar':labels[optionIndex],'en':labels[optionIndex]}}
        ];
        question['correctOptionIds']=[
          for(final answerIndex in indexes)
            'option_'+answerIndex.toString().padLeft(2,'0')
        ];
      }
      questions.add(question);
    }
    final assessment={
      'id':'assessment_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'scope':'course','status':'draft','version':1,
      'passThresholdPercent':60,'questions':questions,
    };
    await _request('POST','/api/v1/creator/courses/$courseId/assessments',
      body:{'assessment':assessment},accepted:{201});
    _assessmentTitle.clear();
    for(final draft in _questionDrafts){draft.dispose();}
    _questionDrafts
      ..clear()
      ..add(_CreatorQuestionDraft());
    await _loadAssessments(courseId);
  });

  void _addLessonBlock() =>
      setState(() => _lessonBlocks.add(_CreatorLessonBlockDraft()));

  void _removeLessonBlock(int index) {
    if (_lessonBlocks.length <= 1) return;
    final removed = _lessonBlocks.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  void _loadUnitForEdit(Map<String, dynamic> unit) {
    final title = unit['title'] is Map ? unit['title'] as Map : const {};
    _editUnitTitleAr.text = title['ar']?.toString() ?? '';
    _editUnitTitleEn.text = title['en']?.toString() ?? _editUnitTitleAr.text;
    _editingUnitId = unit['id']?.toString();
  }

  Future<void> _updateUnitTitle() => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    final unitId = _editingUnitId;
    if (courseId == null || levelId == null || unitId == null) {
      throw Exception('اختر الوحدة المراد تعديلها.');
    }
    final titleAr = _editUnitTitleAr.text.trim();
    final titleEn = _editUnitTitleEn.text.trim();
    if (titleAr.length < 2 || titleEn.length < 2) {
      throw Exception('أدخل عنوان الوحدة بالعربية والإنجليزية.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    final index = units.indexWhere((item) =>
        item is Map && item['id']?.toString() == unitId);
    if (index < 0) throw Exception('الوحدة لم تعد موجودة.');
    final unit = Map<String, dynamic>.from(units[index] as Map);
    unit['title'] = {'ar': titleAr, 'en': titleEn};
    units[index] = unit;
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    await _loadLevels(courseId);
  });

  Future<void> _moveUnit(String unitId, int delta) => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر الدورة والمستوى أولاً.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    final index = units.indexWhere((item) =>
        item is Map && item['id']?.toString() == unitId);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= units.length) return;
    final moved = units.removeAt(index);
    units.insert(target, moved);
    for (var position = 0; position < units.length; position++) {
      if (units[position] is Map) {
        final item = Map<String, dynamic>.from(units[position] as Map);
        item['order'] = position * 1000;
        units[position] = item;
      }
    }
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    await _loadLevels(courseId);
  });

  Future<void> _moveLesson(String unitId, String lessonId, int delta) =>
      _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر الدورة والمستوى أولاً.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    final unitIndex = units.indexWhere((item) =>
        item is Map && item['id']?.toString() == unitId);
    if (unitIndex < 0) throw Exception('الوحدة غير موجودة.');
    final unit = Map<String, dynamic>.from(units[unitIndex] as Map);
    final lessons = (unit['lessons'] as List? ?? []).toList();
    final index = lessons.indexWhere((item) =>
        item is Map && item['id']?.toString() == lessonId);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= lessons.length) return;
    final moved = lessons.removeAt(index);
    lessons.insert(target, moved);
    for (var position = 0; position < lessons.length; position++) {
      if (lessons[position] is Map) {
        final item = Map<String, dynamic>.from(lessons[position] as Map);
        item['order'] = position * 1000;
        lessons[position] = item;
      }
    }
    unit['lessons'] = lessons;
    units[unitIndex] = unit;
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    await _loadLevels(courseId);
  });

  void _beginEditLesson(Map<String, dynamic> lesson) {
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    _lessonBlocks.clear();
    _lessonTitle.text = lesson['title'] is Map
        ? (lesson['title']['ar']?.toString() ?? '')
        : (lesson['title']?.toString() ?? '');
    _lessonTitleEn.text = lesson['title'] is Map
        ? ((lesson['title']['en']?.toString().trim().isNotEmpty ?? false)
            ? lesson['title']['en'].toString()
            : (lesson['title']['ar']?.toString() ?? ''))
        : (lesson['title']?.toString() ?? '');
    final blocks = (lesson['content'] is Map
            ? lesson['content']['blocks'] as List? : null) ?? const [];
    for (final raw in blocks) {
      if (raw is! Map) continue;
      final draft = _CreatorLessonBlockDraft();
      draft.type = raw['type']?.toString() ?? 'text';
      draft.content.text = draft.type == 'code'
          ? (raw['code']?.toString() ?? '')
          : (raw['text'] is Map
              ? (raw['text']['ar']?.toString() ?? '')
              : (raw['text']?.toString() ?? ''));
      draft.contentEn.text = raw['text'] is Map
          ? ((raw['text']['en']?.toString().trim().isNotEmpty ?? false)
              ? raw['text']['en'].toString()
              : (raw['text']['ar']?.toString() ?? ''))
          : (raw['text']?.toString() ?? '');
      _lessonBlocks.add(draft);
    }
    if (_lessonBlocks.isEmpty) _lessonBlocks.add(_CreatorLessonBlockDraft());
    setState(() => _editingLessonId = lesson['id']?.toString());
  }

  void _cancelEditLesson() {
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    _lessonBlocks
      ..clear()
      ..add(_CreatorLessonBlockDraft());
    _lessonTitle.clear();
    _lessonTitleEn.clear();
    setState(() => _editingLessonId = null);
  }

  Future<void> _createLesson() => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر دورة ومستوى أولاً.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []);
    if (units.isEmpty) throw Exception('لا توجد وحدة في هذا المستوى.');
    final unitIndex = units.indexWhere((item) => item is Map &&
        item['id']?.toString() == _selectedUnitId);
    final targetUnitIndex = unitIndex >= 0 ? unitIndex : 0;
    final unit = Map<String, dynamic>.from(units[targetUnitIndex] as Map);
    final lessons = (unit['lessons'] as List? ?? []).toList();
    final title = _lessonTitle.text.trim();
    final titleEn = _lessonTitleEn.text.trim();
    if (title.length < 2 || titleEn.length < 2 || _lessonBlocks.isEmpty || _lessonBlocks.length > 100) {
      throw Exception('أدخل عنوان الدرس بالعربية والإنجليزية وأضف كتلة محتوى واحدة على الأقل.');
    }
    final contentBlocks = <Map<String, dynamic>>[];
    for (final block in _lessonBlocks) {
      final value = block.content.text.trim();
      final valueEn = block.contentEn.text.trim();
      if (value.isEmpty || (block.type != 'code' && valueEn.isEmpty)) {
        throw Exception('أدخل المحتوى بالعربية والإنجليزية لكل كتلة.');
      }
      if (block.type == 'code') {
        contentBlocks.add({'type': 'code', 'code': value});
      } else {
        contentBlocks.add({
          'type': block.type,
          'text': {'ar': value, 'en': valueEn},
        });
      }
    }
    if (_editingLessonId != null) {
      final lessonIndex = lessons.indexWhere((item) => item is Map &&
          item['id']?.toString() == _editingLessonId);
      if (lessonIndex < 0) throw Exception('الدرس المراد تعديله لم يعد موجوداً في هذه الوحدة.');
      final updated = Map<String, dynamic>.from(lessons[lessonIndex] as Map);
      updated['title'] = {'ar': title, 'en': titleEn};
      updated['contentVersion'] =
          ((updated['contentVersion'] as num?)?.toInt() ?? 1) + 1;
      updated['content'] = {'blocks': contentBlocks};
      lessons[lessonIndex] = updated;
    } else {
      lessons.add({
        'id': 'lesson_' + DateTime.now().microsecondsSinceEpoch.toString(),
        'title': {'ar': title, 'en': titleEn},
        'order': lessons.length * 1000,
        'status': 'draft',
        'contentVersion': 1,
        'content': {'blocks': contentBlocks},
      });
    }
    unit['lessons'] = lessons;
    units[targetUnitIndex] = unit;
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    _lessonTitle.clear();
    _lessonTitleEn.clear();
    _editingLessonId = null;
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    _lessonBlocks
      ..clear()
      ..add(_CreatorLessonBlockDraft());
    await _loadLevels(courseId);
  });

  Future<void> _linkChannel() => _perform(() async {
    await _request('POST', '/api/v1/creator/channels/youtube', body: {
      'externalChannelId': _channelId.text.trim(),
      'channelTitle': _channelTitle.text.trim(),
      'channelUrl': _channelUrl.text.trim(),
    }, accepted: {201});
    _channelId.clear();
    _channelTitle.clear();
    _channelUrl.clear();
    final result = await _request('GET', '/api/v1/creator/channels');
    if (mounted) {
      setState(() => _channels = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _createPlaylist() => _perform(() async {
    final created = await _request('POST', '/api/v1/creator/playlists', body: {
      'title': _playlistTitle.text.trim(),
      'description': _playlistDescription.text.trim(),
      'sourceUrl': _playlistUrl.text.trim(),
    }, accepted: {201});
    _playlistTitle.clear();
    _playlistDescription.clear();
    _playlistUrl.clear();
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() {
        _playlists = (result['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _selectedPlaylistId = created['id']?.toString();
        _playlistItems = [];
      });
    }
  });

  Future<void> _loadPlaylistItems(String playlistId) async {
    final result = await _request(
        'GET', '/api/v1/creator/playlists/$playlistId/items');
    if (mounted) {
      setState(() => _playlistItems = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  }

  Future<void> _addVideo() => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    await _request('POST',
        '/api/v1/creator/playlists/$playlistId/items', body: {
      'videoUrl': _videoUrl.text.trim(),
      'title': _videoTitle.text.trim(),
      'description': _videoDescription.text.trim(),
    }, accepted: {201});
    _videoUrl.clear();
    _videoTitle.clear();
    _videoDescription.clear();
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    final target = index + delta;
    if (target < 0 || target >= _playlistItems.length) return;
    final reordered = List<Map<String, dynamic>>.from(_playlistItems);
    final moved = reordered.removeAt(index);
    reordered.insert(target, moved);
    await _request('PUT',
        '/api/v1/creator/playlists/$playlistId/items/order', body: {
      'itemIds': reordered.map((item) => item['id'].toString()).toList(),
    }, accepted: {204});
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _submitPlaylist(Map<String, dynamic> playlist) =>
      _perform(() async {
    final id = playlist['id'].toString();
    await _request('POST', '/api/v1/creator/playlists/$id/submit',
        body: {}, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() => _playlists = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Widget _field(TextEditingController controller, String label,
          {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مساحة المدرس وصانع المحتوى'),
        actions: [
          IconButton(
            tooltip: 'الأرباح وطلبات السحب',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const CreatorEarningsPage(),
            )),
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
          IconButton(
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_workspace == null) ...[
            const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
            _field(_educatorName, 'الاسم الذي سيظهر للطلاب'),
            _field(_educatorBio, 'نبذة تعريفية'),
            _field(_educatorCountryCode, 'رمز الدولة (اختياري)', hint: 'SY أو TR أو US'),
            _field(_educatorTimeZone, 'المنطقة الزمنية (اختياري)', hint: 'Asia/Damascus'),
            _field(_educatorLanguages, 'لغات التدريس', hint: 'ar,en,fr'),
            _field(_educatorTeachingModes, 'أنماط التدريس', hint: 'online,in_person,hybrid'),
            _field(_educatorExperienceYears, 'سنوات الخبرة (اختياري)'),
            _field(_educatorCategories, 'رموز التصنيفات المهنية (اختياري)', hint: 'school_teacher,tutor,professional_trainer,lecturer'),
            const Text('افصل القيم بفواصل. يجب أن تكون رموز التصنيفات مفعلة في المنصة.'),
            FilledButton.icon(
              onPressed: _busy ? null : _saveEducatorProfile,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('حفظ الملف التعريفي'),
            ),
            const Divider(height: 28),
            const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
            const SizedBox(height: 12),
            _field(_slug, 'اسم الرابط العام', hint: 'instructor-name'),
            const Text('حدد صفاتك المهنية والتعليمية (يمكن اختيار أكثر من صفة).'),
            ...[
              ('independent_teacher', 'مدرس مستقل'),
              ('professional_trainer', 'مدرب محترف'),
              ('private_tutor', 'مدرس خصوصي'),
              ('university_lecturer', 'محاضر جامعي'),
              ('youtube_educator', 'صانع محتوى تعليمي على YouTube'),
            ].map((option) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _creatorTypes.contains(option.$1),
              title: Text(option.$2),
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: _busy ? null : (selected) {
                setState(() {
                  if (selected == true) {
                    _creatorTypes.add(option.$1);
                  } else {
                    _creatorTypes.remove(option.$1);
                  }
                });
              },
            )),
            FilledButton.icon(
              onPressed: _busy || _creatorTypes.isEmpty ? null : _createWorkspace,
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('إنشاء مساحة المدرس'),
            ),
          ] else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: Text(_workspace!['publicSlug']?.toString() ?? 'مساحة صانع المحتوى'),
                subtitle: Text('الحالة: ' + (_workspace!['status']?.toString() ?? '—')),
              ),
            ),
            const SizedBox(height: 20),
            Text('رموز إحالة الطلاب', style: Theme.of(context).textTheme.titleLarge),
            const Text(
              'أنشئ رمزاً وشاركه مع طلابك أو متابعي قناتك. تُسجّل المنصة إحالة الطالب لأول رمز صالح يستخدمه بعد إنشاء الحساب.',
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _createReferralCode,
              icon: const Icon(Icons.add_link_outlined),
              label: const Text('إنشاء رمز إحالة جديد'),
            ),
            if (_referralCodes.isEmpty)
              const Text('لم تنشئ رموز إحالة بعد.'),
            for (final referral in _referralCodes)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.card_giftcard_outlined),
                  title: Text(referral['code']?.toString() ?? '—'),
                  subtitle: Text(
                    'الحالة: ${referral['status'] ?? '—'} • الإحالات المسجلة: ${referral['attributionCount'] ?? 0}\nالوجهة: ${referral['landingPath'] ?? '—'}',
                  ),
                  isThreeLine: true,
                  trailing: Wrap(
                    spacing: 0,
                    children: [
                      IconButton(
                        tooltip: 'نسخ رابط الإحالة',
                        onPressed: _busy ? null : () => _copyReferralCode(referral['code'].toString()),
                        icon: const Icon(Icons.copy_outlined),
                      ),
                      if (referral['status'] == 'active')
                        IconButton(
                          tooltip: 'إيقاف الرمز مؤقتاً',
                          onPressed: _busy ? null : () => _updateReferralCodeStatus(referral, 'paused'),
                          icon: const Icon(Icons.pause_circle_outline),
                        )
                      else if (referral['status'] == 'paused')
                        IconButton(
                          tooltip: 'إعادة تفعيل الرمز',
                          onPressed: _busy ? null : () => _updateReferralCodeStatus(referral, 'active'),
                          icon: const Icon(Icons.play_circle_outline),
                        ),
                      if (referral['status'] != 'revoked')
                        IconButton(
                          tooltip: 'إلغاء الرمز نهائياً',
                          onPressed: _busy ? null : () => _updateReferralCodeStatus(referral, 'revoked'),
                          icon: const Icon(Icons.block_outlined),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),
            Text('دوراتي التعليمية', style: Theme.of(context).textTheme.titleLarge),
            if (_workspace!['status'] != 'active')
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('يمكنك إنشاء الدورات بعد موافقة الإدارة وتفعيل مساحة المدرس.'),
                ),
              ),
            if (_workspace!['status'] == 'active') ...[
              _field(_courseTitle, 'عنوان الدورة'),
              _field(_courseDescription, 'وصف الدورة'),
              FilledButton.icon(
                onPressed: _busy ? null : _createCourse,
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('إنشاء دورة تعليمية كمسودة'),
              ),
              if (_courses.isEmpty) const Text('لم تنشئ دورات بعد.'),
              for (final course in _courses)
                Card(
                  child: ListTile(
                    selected: course['id']?.toString() == _selectedCourseId,
                    leading: const Icon(Icons.menu_book_outlined),
                    title: Text(course['title']?.toString() ?? 'دورة تعليمية'),
                    subtitle: Text('الحالة: ' + (course['status']?.toString() ?? 'draft') +
                        ' • الإصدار: ' + (course['version']?.toString() ?? '1')),
                    onTap: _busy ? null : () async {
                      setState(() {
                        _selectedCourseId = course['id'].toString();
                        _loadCourseMetadata(course);
                        _selectedLevelId = null;
                        _selectedUnitId = null;
                        _editingUnitId = null;
                        _editingLessonId = null;
                        _levels = [];
                      });
                      await _loadLevels(course['id'].toString());
                      await _loadAssessments(course['id'].toString());
                    },
                    trailing: course['status'] == 'draft'
                        ? IconButton(
                            tooltip: 'إرسال الدورة للمراجعة',
                            onPressed: _busy ? null : () => _submitCourse(course),
                            icon: const Icon(Icons.send_outlined),
                          )
                        : const Icon(Icons.lock_outline),
                  ),
                ),
              if (_selectedCourseId != null) ...[
                const Divider(height: 24),
                Text('تسعير الدورة حسب الدولة والعملة', style: Theme.of(context).textTheme.titleMedium),
                _field(_priceCountryCode, 'رمز الدولة (SY أو TR)'),
                _field(_priceCurrencyCode, 'رمز العملة (SYP أو TRY أو USD)'),
                _field(_coursePriceMinor, 'السعر بالوحدات الصغرى', keyboard: TextInputType.number),
                FilledButton.icon(onPressed: _busy ? null : _saveCoursePrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر السوق للدورة')),
              ],
              if (_selectedCourseId != null && _courses.any((course) =>
                  course['id'].toString() == _selectedCourseId && course['status'] == 'draft')) ...[
                const Divider(height: 24),
                Text('بيانات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                _field(_editCourseTitleAr, 'اسم الدورة بالعربية'),
                _field(_editCourseTitleEn, 'اسم الدورة بالإنجليزية'),
                _field(_editCourseDescriptionAr, 'وصف الدورة بالعربية', maxLines: 3),
                _field(_editCourseDescriptionEn, 'وصف الدورة بالإنجليزية', maxLines: 3),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _updateCourseMetadata(
                      _courses.firstWhere((item) =>
                          item['id'].toString() == _selectedCourseId)),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ بيانات الدورة'),
                ),
                const Divider(height: 24),
                Text('مستويات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                if (_levels.isEmpty) const Text('لم تضف مستويات لهذه الدورة بعد.'),
                for (final level in _levels)
                  ListTile(
                    selected: level['id']?.toString() == _selectedLevelId,
                    leading: const Icon(Icons.layers_outlined),
                    title: Text(level['title'] is Map
                        ? (level['title']['ar']?.toString() ?? 'مستوى')
                        : (level['title']?.toString() ?? 'مستوى')),
                    subtitle: Text('الإصدار: ' + (level['version']?.toString() ?? '1')),
                    onTap: () => setState(() {
                      _selectedLevelId = level['id'].toString();
                      _editingUnitId = null;
                      _editingLessonId = null;
                      final units = level['units'] as List? ?? const [];
                      _selectedUnitId = units.isEmpty
                          ? null
                          : (units.first as Map)['id']?.toString();
                    }),
                  ),
                if (_selectedLevelId != null && _levels.any((level) =>
                    level['id'].toString() == _selectedLevelId)) ...[
                  const SizedBox(height: 8),
                  Text('وحدات المستوى المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  for (var unitIndex = 0;
                      unitIndex < ((_levels.firstWhere((level) =>
                          level['id'].toString() == _selectedLevelId)['units']
                          as List? ?? const []).length);
                      unitIndex++)
                    if ((_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List)[unitIndex] is Map)
                      Builder(builder: (context) {
                        final unit = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List)[unitIndex] as Map;
                        final unitId = unit['id']?.toString() ?? '';
                        final unitCount = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List).length;
                        return ListTile(
                          dense: true,
                          selected: unitId == _selectedUnitId,
                          leading: const Icon(Icons.folder_open_outlined),
                          title: Text(unit['title'] is Map
                              ? (unit['title']['ar']?.toString() ?? 'وحدة')
                              : 'وحدة'),
                          subtitle: Text('الدروس: ' +
                              ((unit['lessons'] as List?)?.length ?? 0).toString()),
                          onTap: () => setState(() {
                            _selectedUnitId = unitId;
                            _editingLessonId = null;
                            _loadUnitForEdit(Map<String, dynamic>.from(unit));
                          }),
                          trailing: Wrap(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'تحريك الوحدة لأعلى',
                                onPressed: _busy || unitIndex == 0
                                    ? null : () => _moveUnit(unitId, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: 'تحريك الوحدة لأسفل',
                                onPressed: _busy || unitIndex == unitCount - 1
                                    ? null : () => _moveUnit(unitId, 1),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                            ],
                          ),
                        );
                      }),
                  if (_selectedUnitId != null) ...[
                    const SizedBox(height: 8),
                    Text('دروس الوحدة المختارة',
                        style: Theme.of(context).textTheme.titleSmall),
                    for (final unit in (_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List? ?? const []))
                      if (unit is Map &&
                          unit['id']?.toString() == _selectedUnitId)
                        for (var lessonIndex = 0;
                            lessonIndex < ((unit['lessons'] as List? ?? const []).length);
                            lessonIndex++)
                          if ((unit['lessons'] as List)[lessonIndex] is Map)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.article_outlined),
                              title: Text((unit['lessons'] as List)[lessonIndex]['title'] is Map
                                  ? ((unit['lessons'] as List)[lessonIndex]['title']['ar']?.toString() ?? 'درس')
                                  : ((unit['lessons'] as List)[lessonIndex]['title']?.toString() ?? 'درس')),
                              subtitle: Text('الحالة: ' +
                                  (((unit['lessons'] as List)[lessonIndex]['status'])?.toString() ?? 'draft')),
                              trailing: Wrap(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'تحريك لأعلى',
                                    onPressed: _busy || lessonIndex == 0
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), -1),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    tooltip: 'تحريك لأسفل',
                                    onPressed: _busy || lessonIndex == ((unit['lessons'] as List).length - 1)
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), 1),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                  if ((unit['lessons'] as List)[lessonIndex]['status'] == 'draft')
                                    IconButton(
                                      tooltip: 'تعديل الدرس',
                                      onPressed: _busy
                                          ? null
                                          : () => _beginEditLesson(Map<String, dynamic>.from(
                                              (unit['lessons'] as List)[lessonIndex] as Map)),
                                      icon: const Icon(Icons.edit_outlined),
                                    )
                                  else
                                    const Icon(Icons.lock_outline),
                                ],
                              ),
                            ),
                  ],
                  _field(_unitTitle, 'عنوان الوحدة الجديدة بالعربية'),
                  _field(_unitTitleEn, 'عنوان الوحدة الجديدة بالإنجليزية'),
                  if (_editingUnitId != null) ...[
                    _field(_editUnitTitleAr, 'عنوان الوحدة بالعربية'),
                    _field(_editUnitTitleEn, 'عنوان الوحدة بالإنجليزية'),
                    FilledButton.icon(
                      onPressed: _busy ? null : _updateUnitTitle,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('حفظ عنوان الوحدة'),
                    ),
                  ],

                  FilledButton.icon(
                    onPressed: _busy ? null : _createUnit,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('إضافة وحدة إلى المستوى'),
                  ),
                ],
                _field(_levelTitle, 'عنوان المستوى الجديد'),
                FilledButton.icon(
                  onPressed: _busy ? null : _createLevel,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة مستوى أولي'),
                ),
                const Divider(height: 28),
                Text('اختبارات الدورة',style:Theme.of(context).textTheme.titleMedium),
                if(_assessments.isEmpty)const Text('لا توجد اختبارات لهذه الدورة بعد.'),
                for(final assessment in _assessments)
                  ListTile(
                    leading:const Icon(Icons.quiz_outlined),
                    title:Text(assessment['title'] is Map
                      ? (assessment['title']['ar']?.toString()??'اختبار')
                      : (assessment['title']?.toString()??'اختبار')),
                    subtitle:Text('الأسئلة: '+((assessment['questions'] as List? ?? const []).length).toString()+
                      ' • الحالة: '+(assessment['status']?.toString()??'draft')),
                  ),
                _field(_assessmentTitle,'عنوان الاختبار'),
                for(var questionIndex=0;questionIndex<_questionDrafts.length;questionIndex++)
                  Card(child:Padding(
                    padding:const EdgeInsets.all(12),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(children:[
                        Expanded(child:Text('السؤال '+(questionIndex+1).toString(),
                          style:Theme.of(context).textTheme.titleSmall)),
                        if(_questionDrafts.length>1)IconButton(
                          tooltip:'حذف السؤال',
                          onPressed:_busy?null:()=>_removeQuestionDraft(questionIndex),
                          icon:const Icon(Icons.delete_outline)),
                      ]),
                      _field(_questionDrafts[questionIndex].prompt,'نص السؤال'),
                      DropdownButtonFormField<String>(
                        value:_questionDrafts[questionIndex].type,
                        decoration:const InputDecoration(labelText:'نوع السؤال'),
                        items:const [
                          DropdownMenuItem(value:'single_choice',child:Text('اختيار واحد')),
                          DropdownMenuItem(value:'multiple_choice',child:Text('اختيارات متعددة')),
                          DropdownMenuItem(value:'short_answer',child:Text('إجابة قصيرة')),
                        ],
                        onChanged:_busy?null:(value)=>setState(()=>
                          _questionDrafts[questionIndex].type=value??'single_choice'),
                      ),
                      const SizedBox(height:8),
                      _field(_questionDrafts[questionIndex].points,'الدرجة'),
                      if(_questionDrafts[questionIndex].type=='short_answer')...[
                        _field(_questionDrafts[questionIndex].correctAnswers,'الإجابات الصحيحة المقبولة (كل إجابة بسطر)',maxLines:3),
                      ]else...[
                        _field(_questionDrafts[questionIndex].options,'الخيارات (كل خيار بسطر)',maxLines:4),
                        _field(_questionDrafts[questionIndex].correctAnswers,
                          _questionDrafts[questionIndex].type=='single_choice'
                            ? 'رقم الخيار الصحيح' : 'أرقام الخيارات الصحيحة مفصولة بفواصل'),
                      ],
                    ]),
                  )),
                OutlinedButton.icon(onPressed:_busy?null:_addQuestionDraft,
                  icon:const Icon(Icons.add),label:const Text('إضافة سؤال')),
                FilledButton.icon(onPressed:_busy?null:_createAssessment,
                  icon:const Icon(Icons.save_outlined),label:const Text('حفظ الاختبار كمسودة')),
                if (_selectedLevelId != null) ...[
                  const Divider(height: 24),
                  Text(_editingLessonId == null ? 'إضافة درس إلى الوحدة' : 'تعديل الدرس المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  _field(_lessonTitle, 'عنوان الدرس بالعربية'),
                  _field(_lessonTitleEn, 'عنوان الدرس بالإنجليزية'),
                  for (var blockIndex = 0;
                      blockIndex < _lessonBlocks.length;
                      blockIndex++)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text('كتلة المحتوى ' +
                                    (blockIndex + 1).toString())),
                                if (_lessonBlocks.length > 1)
                                  IconButton(
                                    tooltip: 'حذف الكتلة',
                                    onPressed: _busy
                                        ? null
                                        : () => _removeLessonBlock(blockIndex),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            DropdownButtonFormField<String>(
                              value: _lessonBlocks[blockIndex].type,
                              decoration: const InputDecoration(
                                  labelText: 'نوع المحتوى'),
                              items: const [
                                DropdownMenuItem(value: 'text', child: Text('نص')),
                                DropdownMenuItem(value: 'heading', child: Text('عنوان فرعي')),
                                DropdownMenuItem(value: 'quote', child: Text('اقتباس')),
                                DropdownMenuItem(value: 'callout', child: Text('ملاحظة')),
                                DropdownMenuItem(value: 'code', child: Text('كتلة برمجية')),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) => setState(() =>
                                      _lessonBlocks[blockIndex].type =
                                          value ?? 'text'),
                            ),
                            const SizedBox(height: 8),
                            _field(
                              _lessonBlocks[blockIndex].content,
                              _lessonBlocks[blockIndex].type == 'code'
                                  ? 'محتوى الكود'
                                  : 'النص بالعربية',
                              maxLines: _lessonBlocks[blockIndex].type == 'code'
                                  ? 8
                                  : 4,
                            ),
                            if (_lessonBlocks[blockIndex].type != 'code')
                              _field(
                                _lessonBlocks[blockIndex].contentEn,
                                'النص بالإنجليزية',
                                maxLines: 4,
                              ),
                          ],
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || _lessonBlocks.length >= 100
                        ? null
                        : _addLessonBlock,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة كتلة محتوى'),
                  ),
                  Row(children: [
                    Expanded(child: FilledButton.icon(
                      onPressed: _busy ? null : _createLesson,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_editingLessonId == null ? 'حفظ الدرس كمسودة' : 'حفظ تعديلات الدرس'),
                    )),
                    if (_editingLessonId != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : _cancelEditLesson,
                        child: const Text('إلغاء'),
                      ),
                    ],
                  ]),
                ],
              ],
            ],
            const Divider(height: 32),
            Text('قنوات YouTube المرتبطة',
                style: Theme.of(context).textTheme.titleLarge),
            if (_channels.isEmpty) const Text('لم تربط قناة بعد.'),
            for (final channel in _channels)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.smart_display_outlined),
                  title: Text(channel['channelTitle']?.toString() ?? 'قناة YouTube'),
                  subtitle: Text(
                    (channel['channelUrl']?.toString() ?? '') +
                    ' • حالة التحقق: ' +
                    (channel['verificationStatus']?.toString() ?? 'pending'),
                  ),
                ),
              ),
            _field(_channelTitle, 'اسم القناة'),
            _field(_channelId, 'معرّف القناة على YouTube'),
            _field(_channelUrl, 'رابط القناة', hint: 'https://www.youtube.com/@yourchannel'),
            FilledButton.icon(
              onPressed: _busy ? null : _linkChannel,
              icon: const Icon(Icons.link),
              label: const Text('ربط قناة YouTube'),
            ),
            const Divider(height: 32),
            Text('قوائم الدروس التعليمية',
                style: Theme.of(context).textTheme.titleLarge),
            _field(_playlistTitle, 'عنوان قائمة الدروس'),
            _field(_playlistDescription, 'وصف القائمة'),
            _field(_playlistUrl, 'رابط قائمة YouTube',
                hint: 'https://www.youtube.com/playlist?list=...'),
            FilledButton.icon(
              onPressed: _busy ? null : _createPlaylist,
              icon: const Icon(Icons.playlist_add),
              label: const Text('إضافة قائمة دروس'),
            ),
            if (_playlists.isEmpty) const Text('لم تضف أي قائمة بعد.'),
            for (final playlist in _playlists)
              Card(
                child: ListTile(
                  selected: playlist['id']?.toString() == _selectedPlaylistId,
                  leading: const Icon(Icons.video_library_outlined),
                  title: Text(playlist['title']?.toString() ?? 'قائمة تعليمية'),
                  subtitle: Text((playlist['status']?.toString() ?? 'draft') +
                      ' • ' + (playlist['verificationStatus']?.toString() ?? 'unverified')),
                  onTap: _busy ? null : () async {
                    setState(() => _selectedPlaylistId = playlist['id'].toString());
                    await _loadPlaylistItems(playlist['id'].toString());
                  },
                  trailing: playlist['status'] == 'draft'
                      ? IconButton(
                          tooltip: 'إرسال للمراجعة',
                          onPressed: _busy ? null : () => _submitPlaylist(playlist),
                          icon: const Icon(Icons.send_outlined),
                        )
                      : const Icon(Icons.lock_outline),
                ),
              ),
            if (_selectedPlaylistId != null) ...[
              const Divider(height: 32),
              Text('محتوى القائمة المختارة',
                  style: Theme.of(context).textTheme.titleLarge),
              if (_playlistItems.isEmpty)
                const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
              for (var index = 0; index < _playlistItems.length; index++)
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(_playlistItems[index]['title']?.toString() ?? 'درس فيديو'),
                  subtitle: Text(_playlistItems[index]['canonicalUrl']?.toString() ?? ''),
                  trailing: Wrap(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تحريك لأعلى',
                        onPressed: _busy || index == 0 ? null : () => _moveItem(index, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: 'تحريك لأسفل',
                        onPressed: _busy || index == _playlistItems.length - 1
                            ? null : () => _moveItem(index, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
                  onTap: () {
                    final uri = Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString() ?? '');
                    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                ),
              _field(_videoTitle, 'عنوان الفيديو'),
              _field(_videoUrl, 'رابط فيديو YouTube'),
              _field(_videoDescription, 'وصف الفيديو'),
              FilledButton.icon(
                onPressed: _busy ? null : _addVideo,
                icon: const Icon(Icons.add_link),
                label: const Text('إضافة فيديو إلى القائمة'),
              ),
            ],
          ],
        ],
      ),
    ),
  );
}

class AcademyWorkspacePage extends StatelessWidget {
  const AcademyWorkspacePage({required this.memberships, super.key});

  final List<Map<String, dynamic>> memberships;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('مساحة عمل الأكاديميات')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final membership in memberships)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.apartment_outlined),
                    title: Text(membership['academyId'].toString()),
                    subtitle: Text('${membership['role']} • ${membership['status']}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: membership['status'] != 'active' ? null : () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AcademyCoursesPage(
                            academyId: membership['academyId'].toString(),
                            role: membership['role'].toString(),
                          ),
                        )),
                  ),
                ),
            ],
          ),
        ),
      );
}

class AcademyCoursesPage extends StatefulWidget {
  const AcademyCoursesPage({required this.academyId, required this.role, super.key});
  final String academyId;
  final String role;

  @override
  State<AcademyCoursesPage> createState() => _AcademyCoursesPageState();
}

class _AcademyCoursesPageState extends State<AcademyCoursesPage> {
  late Future<Catalogue> _catalogue;
  late Future<Map<String, dynamic>> _members;
  late Future<List<Map<String, dynamic>>> _instructorAssignments;
  final _memberSearch = TextEditingController();
  final _instructorSearch = TextEditingController();
  String? _instructorStatusFilter;
  String _instructorSort = 'email';
  String? _memberRoleFilter;
  String? _memberStatusFilter;
  int _memberPage = 1;
  int _memberTotalCount = 0;
  static const int _memberPageSize = 25;
  final _memberEmail = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  String _memberRole = 'student';
  bool _savingMember = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _catalogue = _loadCatalogue();
    _members = widget.role == 'academy_admin' ? _loadMembers(page: 1) : Future.value({'items': <Map<String, dynamic>>[], 'totalCount': 0, 'page': 1, 'pageSize': _memberPageSize});
    _instructorAssignments = widget.role == 'academy_admin' ? _loadInstructorAssignments() : Future.value(<Map<String, dynamic>>[]);
  }

  Future<Map<String, dynamic>> _loadMembers({int? page}) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final requestedPage = page ?? _memberPage;
    final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members')
        .replace(queryParameters: {
          'page': '$requestedPage',
          'pageSize': '$_memberPageSize',
          if (_memberSearch.text.trim().isNotEmpty) 'search': _memberSearch.text.trim(),
          if (_memberRoleFilter != null) 'role': _memberRoleFilter!,
          if (_memberStatusFilter != null) 'status': _memberStatusFilter!,
        });
    final response = await http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(decoded is Map
          ? decoded['code'] ?? decoded['title'] ?? 'تعذر تحميل أعضاء الأكاديمية'
          : 'تعذر تحميل أعضاء الأكاديمية');
    }
    final data = Map<String, dynamic>.from(decoded as Map);
    if (mounted) {
      _memberPage = (data['page'] as num?)?.toInt() ?? requestedPage;
      _memberTotalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
    }
    return data;
  }

  List<Map<String, dynamic>> _filterInstructorAssignments(List<Map<String, dynamic>> instructors) =>
      filterInstructorAssignments(
        instructors,
        query: _instructorSearch.text,
        membershipStatus: _instructorStatusFilter,
        sort: _instructorSort,
      );

  Future<void> _exportInstructorAssignmentsCsv() async {
    try {
      final instructors = _filterInstructorAssignments(await _instructorAssignments);
      String cell(Object? value) {
        var text = value?.toString() ?? '';
        if (RegExp(r'^[\s]*[=+@\-\t\r]').hasMatch(text)) {
          text = "'$text";
        }
        return '"${text.replaceAll('"', '""')}"';
      }

      const headers = [
        'user_id', 'email', 'membership_status', 'joined_at',
        'assigned_course_count', 'assigned_course_ids',
      ];
      final rows = <String>[headers.map(cell).join(',')];
      for (final instructor in instructors) {
        final courseIds = ((instructor['assignedCourseIds'] as List?) ?? const [])
            .map((id) => id.toString())
            .join(';');
        rows.add([
          instructor['userId'],
          instructor['email'],
          instructor['membershipStatus'],
          instructor['joinedAt'],
          ((instructor['assignedCourseIds'] as List?) ?? const []).length,
          courseIds,
        ].map(cell).join(','));
      }
      final csv = '\\uFEFF${rows.join('\\r\\n')}';
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) setState(() {
        _message = 'تم نسخ كشف توزيع المدربين (${instructors.length} مدرب) بصيغة CSV إلى الحافظة.';
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<List<Map<String, dynamic>>> _loadInstructorAssignments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/instructors/assignments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(decoded is Map
          ? decoded['code'] ?? decoded['title'] ?? 'تعذر تحميل تكليفات المدربين'
          : 'تعذر تحميل تكليفات المدربين');
    }
    return (decoded as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _applyMemberFilters() async {
    setState(() {
      _memberPage = 1;
      _members = _loadMembers(page: 1);
    });
  }

  @override
  void dispose() {
    _memberEmail.dispose();
    _memberSearch.dispose();
    _instructorSearch.dispose();
    _courseId.dispose();
    _courseTitleAr.dispose();
    _courseTitleEn.dispose();
    super.dispose();
  }

  Future<Catalogue> _loadCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/academies/${widget.academyId}/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل مناهج الأكاديمية (HTTP ${response.statusCode})');
    return Catalogue.fromJson(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
  }



  Future<void> _createAcademyCourse(String stage) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final id = _courseId.text.trim();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'schemaVersion': '1.0.0',
          'documentType': 'course',
          'id': id,
          'slug': id.toLowerCase().replaceAll('_', '-'),
          'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'academic': {
            'stage': stage,
            'gradeOrYear': null,
            'subjectId': id,
            'specialtyId': null,
            'qualificationLevel': null,
            'jurisdiction': null,
          },
          'delivery': {'mode': 'self_paced', 'liveProvider': null},
          'language': 'ar',
          'supportedLanguages': ['ar', 'en'],
          'levelRefs': [],
          'assessments': [],
          'instructorIds': [],
          'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إنشاء الدورة');
      if (mounted) setState(() {
        _message = 'تم إنشاء الدورة كمسودة خاصة';
        _catalogue = _loadCatalogue();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  Future<void> _exportMembersCsv() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members/export')
        .replace(queryParameters: {
          if (_memberSearch.text.trim().isNotEmpty) 'search': _memberSearch.text.trim(),
          if (_memberRoleFilter != null) 'role': _memberRoleFilter!,
          if (_memberStatusFilter != null) 'status': _memberStatusFilter!,
        });
    try {
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'تعذر تصدير الأعضاء'
            : 'تعذر تصدير الأعضاء');
      }
      final csv = utf8.decode(response.bodyBytes);
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) setState(() {
        _message = response.headers['x-export-truncated'] == 'true'
            ? 'تم نسخ أول 10000 عضوية مطابقة. قلّص عوامل التصفية للحصول على نتائج أكثر تحديداً.'
            : 'تم نسخ كشف CSV لجميع العضويات المطابقة إلى الحافظة.';
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _setMemberStatus(Map<String, dynamic> member, String status) async {
    if (status == 'suspended' || status == 'revoked') {
      final isRevocation = status == 'revoked';
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(isRevocation ? 'تأكيد إلغاء العضوية' : 'تأكيد تعليق العضوية'),
            content: Text(isRevocation
                ? 'سيُلغى انضمام ${member['email']} إلى الأكاديمية. يمكن للمدير إعادة تفعيل العضوية لاحقاً. هل تريد المتابعة؟'
                : 'سيُمنع ${member['email']} من استخدام مساحة الأكاديمية مؤقتاً. هل تريد المتابعة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(isRevocation ? 'إلغاء العضوية' : 'تعليق العضوية'),
              ),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': member['email'],
          'role': member['role'],
          'status': status,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تعليق آخر مدير نشط أو تغيير دوره. عيّن مديراً نشطاً آخر أولاً.'
            : 'تعذر تحديث حالة العضوية');
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final alreadyCurrent = body is Map && body['result'] == 'already_current';
      if (mounted) setState(() {
        _message = alreadyCurrent
            ? 'حالة عضوية ${member['email']} مطابقة بالفعل؛ لم يُنشأ تعديل أو سجل تدقيق مكرر.'
            : status == 'active'
                ? 'تم تفعيل عضوية ${member['email']}'
                : 'تم تعليق عضوية ${member['email']}';
        _members = _loadMembers();
        _instructorAssignments = _loadInstructorAssignments();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addMember() async {
    if (_savingMember) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': _memberEmail.text.trim(),
          'role': _memberRole,
          'status': 'active',
        }),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تغيير دور آخر مدير نشط. عيّن مديراً نشطاً آخر أولاً.'
            : body is Map ? body['code'] ?? body['title'] : 'تعذر إضافة العضو');
      }
      final alreadyCurrent = body is Map && body['result'] == 'already_current';
      if (mounted) setState(() {
        _message = alreadyCurrent
            ? 'الدور وحالة العضوية مطابقان بالفعل؛ لم يُنشأ تعديل أو سجل تدقيق مكرر.'
            : 'تم إسناد دور $_memberRole إلى ${_memberEmail.text.trim()}';
        _members = _loadMembers();
        _instructorAssignments = _loadInstructorAssignments();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text('أكاديمية ${widget.academyId}')),
          body: FutureBuilder<Catalogue>(
            future: _catalogue,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError) return Center(child: Text(snapshot.error.toString()));
              final courses = snapshot.data!.courses;
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.role == 'instructor'
                        ? 'الدورات المكلّف بها: ${courses.length}'
                        : 'الدورات والمناهج: ${courses.length}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final course in courses)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.menu_book_outlined),
                        title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                        subtitle: Text('${course['status']} • ${course['reviewStatus']}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => CourseDetailPage(
                            academyId: widget.academyId,
                            courseId: course['id'].toString(),
                          ),
                        )),
                      ),
                    ),


                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('إضافة دورة جديدة', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(controller: _courseId, decoration: const InputDecoration(labelText: 'معرّف الدورة', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleAr, decoration: const InputDecoration(labelText: 'اسم الدورة بالعربية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleEn, decoration: const InputDecoration(labelText: 'اسم الدورة بالإنجليزية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : () {
                        final academy = snapshot.data!.academies.firstWhere(
                          (item) => item['id'] == widget.academyId,
                          orElse: () => {'stage': 'professional'},
                        );
                        _createAcademyCourse(academy['stage']?.toString() ?? 'professional');
                      },
                      child: const Text('إنشاء الدورة كمسودة'),
                    ),
                  ],
                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('أعضاء الأكاديمية وطلبات الانضمام', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _memberSearch,
                      decoration: InputDecoration(
                        labelText: 'البحث بالبريد الإلكتروني',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          tooltip: 'تطبيق البحث',
                          onPressed: _applyMemberFilters,
                          icon: const Icon(Icons.filter_alt_outlined),
                        ),
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _applyMemberFilters(),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: _memberRoleFilter,
                            decoration: const InputDecoration(labelText: 'الدور', border: OutlineInputBorder()),
                            items: const [
                              DropdownMenuItem<String?>(value: null, child: Text('كل الأدوار')),
                              DropdownMenuItem<String?>(value: 'student', child: Text('طالب')),
                              DropdownMenuItem<String?>(value: 'instructor', child: Text('مدرب')),
                              DropdownMenuItem<String?>(value: 'academy_admin', child: Text('مدير أكاديمية')),
                            ],
                            onChanged: (value) {
                              setState(() => _memberRoleFilter = value);
                              _applyMemberFilters();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: _memberStatusFilter,
                            decoration: const InputDecoration(labelText: 'الحالة', border: OutlineInputBorder()),
                            items: const [
                              DropdownMenuItem<String?>(value: null, child: Text('كل الحالات')),
                              DropdownMenuItem<String?>(value: 'pending', child: Text('بانتظار الموافقة')),
                              DropdownMenuItem<String?>(value: 'active', child: Text('نشط')),
                              DropdownMenuItem<String?>(value: 'suspended', child: Text('معلّق')),
                              DropdownMenuItem<String?>(value: 'revoked', child: Text('ملغاة')),
                            ],
                            onChanged: (value) {
                              setState(() => _memberStatusFilter = value);
                              _applyMemberFilters();
                            },
                          ),
                        ),
                      ],
                    ),
                    FutureBuilder<Map<String, dynamic>>(
                      future: _members,
                      builder: (context, memberSnapshot) {
                        if (memberSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (memberSnapshot.hasError) return Text(memberSnapshot.error.toString());
                        final directory = memberSnapshot.data!;
                        final members = (directory['items'] as List)
                            .whereType<Map>()
                            .map((item) => Map<String, dynamic>.from(item))
                            .toList();
                        return Column(
                          children: [
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text('إجمالي النتائج: ${directory['totalCount']} • الصفحة ${directory['page']}'),
                            ),
                            if (members.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text('لا توجد عضويات تطابق معايير البحث الحالية.'),
                              ),
                            for (final member in members)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(member['status'] == 'pending' ? Icons.pending_outlined : Icons.person_outline),
                                title: Text(member['email'].toString()),
                                subtitle: Text('${member['role']} • ${member['status']}'),
                                trailing: member['role'] == 'academy_admin'
                                    ? null
                                    : PopupMenuButton<String>(
                                        tooltip: 'إجراءات العضوية',
                                        onSelected: (status) => _setMemberStatus(member, status),
                                        itemBuilder: (context) => [
                                          if (member['status'] != 'active')
                                            const PopupMenuItem(
                                              value: 'active',
                                              child: ListTile(
                                                dense: true,
                                                leading: Icon(Icons.check_circle_outline),
                                                title: Text('تفعيل العضوية'),
                                              ),
                                            ),
                                          if (member['status'] != 'suspended')
                                            const PopupMenuItem(
                                              value: 'suspended',
                                              child: ListTile(
                                                dense: true,
                                                leading: Icon(Icons.pause_circle_outline),
                                                title: Text('تعليق مؤقت'),
                                              ),
                                            ),
                                          if (member['status'] != 'revoked')
                                            const PopupMenuItem(
                                              value: 'revoked',
                                              child: ListTile(
                                                dense: true,
                                                leading: Icon(Icons.person_off_outlined),
                                                title: Text('إلغاء العضوية'),
                                              ),
                                            ),
                                        ],
                                      ),
                              ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                TextButton.icon(
                                  onPressed: _memberPage <= 1
                                      ? null
                                      : () => setState(() => _members = _loadMembers(page: _memberPage - 1)),
                                  icon: const Icon(Icons.chevron_right),
                                  label: const Text('السابق'),
                                ),
                                TextButton.icon(
                                  onPressed: _memberPage * _memberPageSize >= _memberTotalCount
                                      ? null
                                      : () => setState(() => _members = _loadMembers(page: _memberPage + 1)),
                                  icon: const Icon(Icons.chevron_left),
                                  label: const Text('التالي'),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton.icon(
                                  onPressed: () => setState(() => _members = _loadMembers(page: _memberPage)),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('تحديث الأعضاء'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _exportMembersCsv,
                                  icon: const Icon(Icons.file_download_outlined),
                                  label: const Text('تصدير كل النتائج المطابقة CSV'),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 32),
                    Text('توزيع المدربين على الدورات', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _instructorAssignments,
                      builder: (context, assignmentSnapshot) {
                        if (assignmentSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (assignmentSnapshot.hasError) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(assignmentSnapshot.error.toString()),
                              TextButton.icon(
                                onPressed: () => setState(() => _instructorAssignments = _loadInstructorAssignments()),
                                icon: const Icon(Icons.refresh),
                                label: const Text('إعادة المحاولة'),
                              ),
                            ],
                          );
                        }
                        final allInstructors = assignmentSnapshot.data!;
                        final instructors = _filterInstructorAssignments(allInstructors);
                        final activeCount = instructors.where((item) => item['membershipStatus'] == 'active').length;
                        final assignedCount = instructors.where((item) => ((item['assignedCourseIds'] as List?) ?? const []).isNotEmpty).length;
                        final courseAssignmentCount = instructors.fold<int>(0, (sum, item) =>
                            sum + ((item['assignedCourseIds'] as List?) ?? const []).length);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('إجمالي المدربين: ${allInstructors.length} • المعروضون: ${instructors.length} • النشطون ضمن النتائج: $activeCount • لديهم تكليفات: $assignedCount • إجمالي إسنادات الدورات: $courseAssignmentCount'),
                            TextField(
                              controller: _instructorSearch,
                              decoration: const InputDecoration(
                                labelText: 'البحث بالبريد الإلكتروني للمدرب',
                                prefixIcon: Icon(Icons.search),
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                SizedBox(
                                  width: 220,
                                  child: DropdownButtonFormField<String?>(
                                    value: _instructorStatusFilter,
                                    decoration: const InputDecoration(labelText: 'حالة العضوية', border: OutlineInputBorder()),
                                    items: const [
                                      DropdownMenuItem<String?>(value: null, child: Text('كل الحالات')),
                                      DropdownMenuItem<String?>(value: 'active', child: Text('نشط')),
                                      DropdownMenuItem<String?>(value: 'pending', child: Text('بانتظار الموافقة')),
                                      DropdownMenuItem<String?>(value: 'suspended', child: Text('موقوف')),
                                      DropdownMenuItem<String?>(value: 'revoked', child: Text('ملغى')),
                                    ],
                                    onChanged: (value) => setState(() => _instructorStatusFilter = value),
                                  ),
                                ),
                                SizedBox(
                                  width: 220,
                                  child: DropdownButtonFormField<String>(
                                    value: _instructorSort,
                                    decoration: const InputDecoration(labelText: 'ترتيب النتائج', border: OutlineInputBorder()),
                                    items: const [
                                      DropdownMenuItem(value: 'email', child: Text('البريد الإلكتروني')),
                                      DropdownMenuItem(value: 'assignments', child: Text('عدد الدورات تنازلياً')),
                                      DropdownMenuItem(value: 'status', child: Text('حالة العضوية')),
                                    ],
                                    onChanged: (value) => setState(() => _instructorSort = value ?? 'email'),
                                  ),
                                ),
                              ],
                            ),
                            if (instructors.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(allInstructors.isEmpty
                                    ? 'لا توجد عضويات بصفة مدرب في هذه الأكاديمية.'
                                    : 'لا توجد نتائج تطابق البحث أو الفلاتر الحالية.'),
                              ),
                            for (final instructor in instructors)
                              Builder(builder: (context) {
                                final assignedCourseIds = ((instructor['assignedCourseIds'] as List?) ?? const [])
                                    .map((id) => id.toString())
                                    .toList();
                                String courseTitle(String courseId) {
                                  for (final course in courses) {
                                    if (course['id'].toString() == courseId) {
                                      return _localizedText(course['title']) ?? courseId;
                                    }
                                  }
                                  return courseId;
                                }

                                return Card(
                                  child: ExpansionTile(
                                    leading: Icon(instructor['membershipStatus'] == 'active'
                                        ? Icons.school_outlined
                                        : Icons.person_off_outlined),
                                    title: Text(instructor['email'].toString()),
                                    subtitle: Text(
                                      '${instructor['membershipStatus']} • ${assignedCourseIds.length} دورة مكلّف بها'
                                      '${assignedCourseIds.isEmpty ? ' • لا توجد تكليفات' : ''}',
                                    ),
                                    trailing: const Icon(Icons.expand_more),
                                    children: [
                                      if (assignedCourseIds.isEmpty)
                                        const ListTile(
                                          dense: true,
                                          leading: Icon(Icons.info_outline),
                                          title: Text('لا توجد دورات مسندة لهذا المدرب.'),
                                        ),
                                      for (final courseId in assignedCourseIds)
                                        ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.menu_book_outlined),
                                          title: Text(courseTitle(courseId)),
                                          subtitle: Text('معرّف الدورة: $courseId'),
                                        ),
                                    ],
                                  ),
                                );
                              }),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                TextButton.icon(
                                  onPressed: () => setState(() => _instructorAssignments = _loadInstructorAssignments()),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('تحديث توزيع المدربين'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _exportInstructorAssignmentsCsv,
                                  icon: const Icon(Icons.file_download_outlined),
                                  label: const Text('تصدير كشف المدربين CSV'),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 32),
                    Text('إسناد طالب أو مدرب', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _memberEmail,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب الموجود', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _memberRole,
                      decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                      items: const [
                        DropdownMenuItem(value: 'student', child: Text('طالب')),
                        DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                      ],
                      onChanged: _savingMember ? null : (value) => setState(() => _memberRole = value ?? 'student'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : _addMember,
                      child: _savingMember ? const CircularProgressIndicator() : const Text('إسناد العضوية'),
                    ),
                    if (_message != null) Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_message!),
                    ),
  
                  ],
                ],
              );
            },
          ),
        ),
      );
}

class AdminPaymentProvidersPage extends StatefulWidget {
  const AdminPaymentProvidersPage({super.key});

  @override
  State<AdminPaymentProvidersPage> createState() => _AdminPaymentProvidersPageState();
}

class _AdminPaymentProvidersPageState extends State<AdminPaymentProvidersPage> {
  final _providerKey = TextEditingController();
  final _country = TextEditingController();
  final _currency = TextEditingController();
  String? _environment;
  String? _status;
  List<Map<String, dynamic>> _items = [];
  int _page = 1;
  int _pageSize = 25;
  int _totalCount = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerKey.dispose();
    _country.dispose();
    _currency.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final nextPage = page ?? _page;
      final country = _country.text.trim().toUpperCase();
      final currency = _currency.text.trim().toUpperCase();
      if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}
  const AdminBillingReconciliationPage({super.key});
  @override
  State<AdminBillingReconciliationPage> createState() => _AdminBillingReconciliationPageState();
}

class _AdminBillingReconciliationPageState extends State<AdminBillingReconciliationPage> {
  Map<String, dynamic>? _report;
  String? _error;
  bool _busy = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/reconciliation?limit=100'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 30));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _report = Map<String, dynamic>.from(decoded as Map));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _metric(String title, dynamic value, IconData icon) => Card(
    child: ListTile(leading: Icon(icon), title: Text(title),
      trailing: Text('${value ?? 0}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
  );

  String _issueTitle(String type) => switch (type) {
    'captured_without_commission' => 'دفعة مسجلة دون قيد عمولة',
    'commission_without_payment' => 'قيد عمولة دون معاملة دفع',
    'duplicate_provider_transaction' => 'رقم معاملة مزود مكرر',
    'refund_over_gross' => 'المبلغ المسترد يتجاوز الإجمالي',
    _ => type,
  };

  @override
  Widget build(BuildContext context) {
    final issues = (_report?['issues'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مطابقة دفتر المدفوعات'), actions: [
        IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
      ]),
      body: _busy && _report == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                const Text('فحوصات داخلية للاتساق بين معاملات الدفع ودفتر عمولات المدرسين. لا تمثل هذه النتائج تأكيداً من مزود الدفع أو البنك.',
                  style: TextStyle(color: Colors.grey)),
                if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
                if (_report != null) ...[
                  _metric('دفعات دون قيد عمولة', _report!['capturedWithoutCommissionCount'], Icons.receipt_long),
                  _metric('عمولات دون معاملة دفع', _report!['commissionWithoutPaymentCount'], Icons.account_balance_wallet_outlined),
                  _metric('مراجع مزود مكررة', _report!['duplicateProviderTransactionCount'], Icons.content_copy),
                  _metric('قيود عمولة مكررة', _report!['duplicateCommissionEntryCount'], Icons.library_add_check_outlined),
                  _metric('توزيع عمولة غير متوازن', _report!['commissionSplitMismatchCount'], Icons.balance_outlined),
                  _metric('استردادات أعلى من الإجمالي', _report!['refundOverGrossCount'], Icons.warning_amber),
                  const SizedBox(height: 12),
                  Text('الحالات التي تحتاج مراجعة (${issues.length})', style: Theme.of(context).textTheme.titleMedium),
                  if (issues.isEmpty) const Card(child: ListTile(leading: Icon(Icons.check_circle_outline),
                    title: Text('لم تُكتشف حالات ضمن الفحوصات الحالية.'))),
                  ...issues.map((issue) => Card(child: ListTile(
                    leading: const Icon(Icons.report_gmailerrorred_outlined),
                    title: Text(_issueTitle('${issue['type'] ?? ''}')),
                    subtitle: Text([
                      if (issue['transactionId'] != null) 'المعاملة: ${issue['transactionId']}',
                      if (issue['providerKey'] != null) 'المزود: ${issue['providerKey']}',
                      if (issue['providerTransactionId'] != null) 'مرجع المزود: ${issue['providerTransactionId']}',
                      if (issue['currencyCode'] != null) 'العملة: ${issue['currencyCode']}',
                      if (issue['amountMinor'] != null) 'المبلغ بأصغر وحدة: ${issue['amountMinor']}',
                      if (issue['relatedCount'] != null) 'عدد السجلات: ${issue['relatedCount']}',
                    ].join(' • ')),
                  ))),
                  if (_report!['truncated'] == true)
                    const Padding(padding: EdgeInsets.all(8), child: Text('تم عرض أول 100 حالة فقط؛ استخدم واجهة API لرفع حد العرض حتى 500.')),
                ],
              ]),
            ),
    );
  }
}

class AdminPaymentTransactionsPage extends StatefulWidget {
  const AdminPaymentTransactionsPage({super.key});
  @override
  State<AdminPaymentTransactionsPage> createState() => _AdminPaymentTransactionsPageState();
}

class _AdminPaymentTransactionsPageState extends State<AdminPaymentTransactionsPage> {
  final _currency = TextEditingController();
  final _createdFrom = TextEditingController();
  final _createdTo = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  String? _status;
  String? _error;
  bool _busy = false;
  int _page = 1;
  int _totalCount = 0;
  static const int _pageSize = 25;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() {
    _currency.dispose();
    _createdFrom.dispose();
    _createdTo.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final nextPage = page ?? _page;
      final fromText = _createdFrom.text.trim();
      final toText = _createdTo.text.trim();
      final fromDate = fromText.isEmpty ? null : DateTime.tryParse(fromText);
      final toDate = toText.isEmpty ? null : DateTime.tryParse(toText);
      if ((fromText.isNotEmpty && fromDate == null) || (toText.isNotEmpty && toDate == null)) {
        throw Exception('أدخل التاريخ بصيغة ISO-8601 مثل 2026-12-01T00:00:00Z.');
      }
      if (fromDate != null && toDate != null &&
          (fromDate.toUtc().isAfter(toDate.toUtc()) ||
           toDate.toUtc().difference(fromDate.toUtc()) > const Duration(days: 366))) {
        throw Exception('نطاق التاريخ غير صحيح أو يتجاوز 366 يوماً.');
      }
      final query = <String, String>{
        'page': '$nextPage',
        'pageSize': '$_pageSize',
        if (_status != null) 'status': _status!,
        if (_currency.text.trim().isNotEmpty) 'currencyCode': _currency.text.trim().toUpperCase(),
        if (fromDate != null) 'createdFrom': fromDate.toUtc().toIso8601String(),
        if (toDate != null) 'createdTo': toDate.toUtc().toIso8601String(),
      };
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/transactions').replace(queryParameters: query),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      if (mounted) setState(() {
        _items = (data['items'] as List? ?? const []).whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
        _page = (data['page'] as num?)?.toInt() ?? nextPage;
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final fromText = _createdFrom.text.trim();
      final toText = _createdTo.text.trim();
      final fromDate = fromText.isEmpty ? null : DateTime.tryParse(fromText);
      final toDate = toText.isEmpty ? null : DateTime.tryParse(toText);
      if ((fromText.isNotEmpty && fromDate == null) || (toText.isNotEmpty && toDate == null)) {
        throw Exception('أدخل التاريخ بصيغة ISO-8601 صحيحة قبل التصدير.');
      }
      if (fromDate != null && toDate != null &&
          (fromDate.toUtc().isAfter(toDate.toUtc()) ||
           toDate.toUtc().difference(fromDate.toUtc()) > const Duration(days: 366))) {
        throw Exception('نطاق التاريخ غير صحيح أو يتجاوز 366 يوماً.');
      }
      final baseQuery = <String, String>{
        'pageSize': '100',
        if (_status != null) 'status': _status!,
        if (_currency.text.trim().isNotEmpty) 'currencyCode': _currency.text.trim().toUpperCase(),
        if (fromDate != null) 'createdFrom': fromDate.toUtc().toIso8601String(),
        if (toDate != null) 'createdTo': toDate.toUtc().toIso8601String(),
      };
      final all = <Map<String, dynamic>>[];
      int total = 0;
      for (var page = 1; page <= 50; page++) {
        final response = await http.get(
          Uri.parse('$apiBaseUrl/api/v1/admin/billing/transactions')
              .replace(queryParameters: {...baseQuery, 'page': '$page'}),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20));
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (response.statusCode != 200) {
          throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
        }
        final data = Map<String, dynamic>.from(decoded as Map);
        total = (data['totalCount'] as num?)?.toInt() ?? 0;
        if (total > 5000) throw Exception('عدد النتائج يتجاوز 5000؛ ضيّق نطاق التصفية ثم أعد التصدير.');
        all.addAll((data['items'] as List? ?? const [])
            .whereType<Map>().map((item) => Map<String, dynamic>.from(item)));
        if (all.length >= total || (data['items'] as List? ?? const []).isEmpty) break;
      }
      String csv(dynamic value) {
        final text = value?.toString() ?? '';
        return '"${text.replaceAll('"', '""')}"';
      }
      final rows = <String>[
        ['id', 'status', 'provider', 'learner_email', 'creator_profile_id',
          'currency', 'gross_amount_minor', 'refunded_amount_minor',
          'provider_transaction_id', 'created_at', 'updated_at'].map(csv).join(','),
        ...all.map((item) => [
          item['id'], item['status'], item['providerKey'], item['learnerEmail'],
          item['creatorProfileId'], item['currencyCode'], item['grossAmountMinor'],
          item['refundedAmountMinor'], item['providerTransactionId'],
          item['createdAt'], item['updatedAt'],
        ].map(csv).join(',')),
      ];
      await Clipboard.setData(ClipboardData(text: rows.join('\r\n')));
      if (mounted) setState(() => _error = null);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم نسخ ${all.length} معاملة بصيغة CSV إلى الحافظة.')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(dynamic amount, dynamic currency) =>
      '${(amount as num?)?.toInt() ?? 0} ${currency ?? ''}';

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سجل المعاملات المالية'),
        actions: [IconButton(onPressed: _busy ? null : () => _load(), icon: const Icon(Icons.refresh))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('سجل المعاملات المسجلة لدى المنصة. بيئة الدفع الحالية تجريبية ولا تعني أن بوابة دفع حقيقية مفعّلة.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _status,
            decoration: const InputDecoration(labelText: 'حالة المعاملة', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem<String>(value: null, child: Text('كل الحالات')),
              DropdownMenuItem(value: 'created', child: Text('منشأة')),
              DropdownMenuItem(value: 'pending', child: Text('قيد الانتظار')),
              DropdownMenuItem(value: 'authorized', child: Text('مصرح بها')),
              DropdownMenuItem(value: 'captured', child: Text('محصلة')),
              DropdownMenuItem(value: 'failed', child: Text('فاشلة')),
              DropdownMenuItem(value: 'cancelled', child: Text('ملغاة')),
              DropdownMenuItem(value: 'partially_refunded', child: Text('مستردة جزئياً')),
              DropdownMenuItem(value: 'refunded', child: Text('مستردة')),
            ],
            onChanged: _busy ? null : (value) => setState(() => _status = value),
          ),
          const SizedBox(height: 10),
          TextField(controller: _currency, textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'رمز العملة (اختياري مثل USD)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _createdFrom,
            decoration: const InputDecoration(labelText: 'من تاريخ ISO-8601 (شامل)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _createdTo,
            decoration: const InputDecoration(labelText: 'إلى تاريخ ISO-8601 (غير شامل)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: _busy ? null : () => _load(page: 1),
            icon: const Icon(Icons.filter_alt), label: const Text('تطبيق التصفية')),
          OutlinedButton.icon(onPressed: _busy ? null : _exportCsv,
            icon: const Icon(Icons.file_download_outlined), label: const Text('تصدير النتائج CSV')),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
          Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('عدد النتائج: $_totalCount • الصفحة $_page')),
          if (!_busy && _items.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد معاملات مطابقة.'))),
          for (final item in _items)
            Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_money(item['grossAmountMinor'], item['currencyCode']),
                  style: Theme.of(context).textTheme.titleMedium),
                Text('الحالة: ${item['status']} • المزود: ${item['providerKey']}'),
                if (item['learnerEmail'] != null) SelectableText('بريد المتعلم: ${item['learnerEmail']}'),
                if (item['creatorProfileId'] != null) SelectableText('معرّف مساحة المدرس: ${item['creatorProfileId']}'),
                Text('المبلغ المسترد: ${_money(item['refundedAmountMinor'], item['currencyCode'])}'),
                if (item['providerTransactionId'] != null) SelectableText('مرجع المزود: ${item['providerTransactionId']}'),
                SelectableText('معرّف المعاملة: ${item['id']}'),
                Text('تاريخ الإنشاء: ${item['createdAt']}'),
              ],
            ))),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            OutlinedButton.icon(onPressed: _busy || _page <= 1 ? null : () => _load(page: _page - 1),
              icon: const Icon(Icons.chevron_right), label: const Text('الأحدث')),
            Text('$_page / ${(_totalCount / _pageSize).ceil().clamp(1, 999999)}'),
            OutlinedButton.icon(onPressed: _busy || _page * _pageSize >= _totalCount ? null : () => _load(page: _page + 1),
              icon: const Icon(Icons.chevron_left), label: const Text('الأقدم')),
          ]),
        ],
      ),
    ),
  );
}

class AdminPayoutReviewPage extends StatefulWidget {
  const AdminPayoutReviewPage({super.key});

  @override
  State<AdminPayoutReviewPage> createState() => _AdminPayoutReviewPageState();
}

class _AdminPayoutReviewPageState extends State<AdminPayoutReviewPage> {
  final _providerReference = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerReference.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _items = (decoded as List)
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String id, String status) async {
    if (_busy) return;
    if (status == 'paid') {
      setState(() => _error = 'تأكيد الدفع غير متاح حتى ربط مزود تحويل فعلي والتحقق من نتيجة التحويل.');
      return;
    }
    final reference = _providerReference.text.trim();
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'status': status,
          'providerPayoutReference': reference.isEmpty ? null : reference,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم تحديث طلب السحب إلى الحالة: ${decoded['status'] ?? status}');
      await _loadAfterReview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterReview() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && mounted) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
        setState(() => _items = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // The mutation result is already confirmed; retain the current queue if refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات سحب المدرسين'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'يمكن مراجعة الطلبات والموافقة عليها أو رفضها وبدء معالجتها. تأكيد حالة «مدفوع» معطّل حالياً حتى يتوفر تكامل تحويل فعلي يتحقق من نتيجة المزود؛ إدخال مرجع يدوي لا يثبت وصول الأموال.',
          ),
          const SizedBox(height: 12),
          _field(_providerReference, 'مرجع متابعة اختياري لدى مزود التحويل'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
          if (_message != null)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
          if (!_busy && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد طلبات سحب مفتوحة حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['amountMinor']} ${item['currencyCode']} • ${item['status']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText('المدرس: ${item['creatorProfileId']}'),
                    SelectableText('المزود: ${item['payoutProvider']}'),
                    SelectableText('مرجع الوجهة: ${item['destinationReference']}'),
                    Text('تاريخ الطلب: ${item['createdAt']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'under_review'),
                          child: const Text('قيد المراجعة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'approved'),
                          child: const Text('موافقة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'rejected'),
                          child: const Text('رفض'),
                        ),
                        if (item['status'] == 'approved')
                          OutlinedButton(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'processing'),
                            child: const Text('بدء تنفيذ التحويل'),
                          ),
                        if (item['status'] == 'processing') ...[
                          OutlinedButton(
                            onPressed: _busy ? null : () => _review(item['id'].toString(), 'failed'),
                            child: const Text('تعذّر التحويل'),
                          ),
                          const Chip(
                            avatar: Icon(Icons.lock_outline, size: 16),
                            label: Text('تأكيد الدفع غير متاح قبل تكامل المزود'),
                          ),
                        ],
                        if (['requested', 'under_review', 'approved'].contains(item['status']))
                          OutlinedButton(
                            onPressed: _busy ? null : () => _review(item['id'].toString(), 'cancelled'),
                            child: const Text('إلغاء الطلب'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}

class AdminAuditLogPage extends StatefulWidget {
  const AdminAuditLogPage({super.key});

  @override
  State<AdminAuditLogPage> createState() => _AdminAuditLogPageState();
}

class _AdminAuditLogPageState extends State<AdminAuditLogPage> {
  final _academyId = TextEditingController();
  final _action = TextEditingController();
  final _resourceType = TextEditingController();
  final _actorEmail = TextEditingController();
  final _createdFrom = TextEditingController();
  final _createdTo = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  int _page = 1;
  int _pageSize = 50;
  int _totalCount = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _academyId.dispose();
    _action.dispose();
    _resourceType.dispose();
    _actorEmail.dispose();
    _createdFrom.dispose();
    _createdTo.dispose();
    super.dispose();
  }

  Future<void> _exportCsv() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final query = <String, String>{};
      final academyId = _academyId.text.trim();
      final action = _action.text.trim();
      final resourceType = _resourceType.text.trim();
      final actorEmail = _actorEmail.text.trim();
      final createdFrom = _createdFrom.text.trim();
      final createdTo = _createdTo.text.trim();
      if (academyId.isNotEmpty) query['academyId'] = academyId;
      if (action.isNotEmpty) query['action'] = action;
      if (resourceType.isNotEmpty) query['resourceType'] = resourceType;
      if (actorEmail.isNotEmpty) query['actorEmail'] = actorEmail;
      if (createdFrom.isNotEmpty) query['createdFrom'] = createdFrom;
      if (createdTo.isNotEmpty) query['createdTo'] = createdTo;
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/audit-events/export')
          .replace(queryParameters: query);
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        String message = 'HTTP ${response.statusCode}';
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map) {
            message = decoded['detail']?.toString() ??
                decoded['title']?.toString() ??
                decoded['code']?.toString() ??
                message;
          }
        } catch (_) {}
        throw Exception(message);
      }
      final csv = utf8.decode(response.bodyBytes, allowMalformed: true)
          .replaceFirst('\uFEFF', '');
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم نسخ ملف CSV إلى الحافظة')),
        );
      }
    } catch (error) {
      if (mounted) setState(() =>
          _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load({bool resetPage = false}) async {
    if (_busy) return;
    if (resetPage) _page = 1;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final query = <String, String>{
        'page': _page.toString(),
        'pageSize': _pageSize.toString(),
      };
      final academyId = _academyId.text.trim();
      final action = _action.text.trim();
      if (academyId.isNotEmpty) query['academyId'] = academyId;
      if (action.isNotEmpty) query['action'] = action;
      final resourceType = _resourceType.text.trim();
      if (resourceType.isNotEmpty) query['resourceType'] = resourceType;
      final actorEmail = _actorEmail.text.trim();
      if (actorEmail.isNotEmpty) query['actorEmail'] = actorEmail;
      final createdFrom = _createdFrom.text.trim();
      final createdTo = _createdTo.text.trim();
      if (createdFrom.isNotEmpty) query['createdFrom'] = createdFrom;
      if (createdTo.isNotEmpty) query['createdTo'] = createdTo;
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/audit-events')
          .replace(queryParameters: query);
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (decoded is! Map) throw const FormatException('صيغة سجل التدقيق غير صحيحة');
      final items = (decoded['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) setState(() {
        _items = items;
        _totalCount = (decoded['totalCount'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() =>
          _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _metadataText(dynamic raw) {
    if (raw is! String || raw.isEmpty) return '{}';
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سجل التدقيق الإداري'),
        actions: [
          IconButton(
            tooltip: 'تحديث السجل',
            onPressed: _busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'يعرض هذا السجل العمليات الإدارية المسجلة في المنصة. اترك معرّف الأكاديمية فارغاً لعرض السجل العام عند الدخول بصلاحية المدير العام.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _academyId,
            decoration: const InputDecoration(
              labelText: 'معرّف الأكاديمية (اختياري للمدير العام)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _action,
            decoration: const InputDecoration(
              labelText: 'تصفية حسب نوع العملية (اختياري)',
              hintText: 'مثال: course.updated',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _resourceType,
            decoration: const InputDecoration(
              labelText: 'نوع المورد (اختياري)',
              hintText: 'مثال: course أو lesson أو membership',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _actorEmail,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني لمنفذ العملية (اختياري)',
              hintText: 'admin@example.com',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _createdFrom,
            decoration: const InputDecoration(
              labelText: 'من تاريخ ووقت (ISO 8601 اختياري)',
              hintText: '2026-12-01T00:00:00Z',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _createdTo,
            decoration: const InputDecoration(
              labelText: 'إلى تاريخ ووقت (ISO 8601 اختياري، غير شامل)',
              hintText: '2026-12-07T00:00:00Z',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : () => _load(resetPage: true),
            icon: const Icon(Icons.filter_alt_outlined),
            label: const Text('تطبيق التصفية'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _exportCsv,
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('تصدير النتائج إلى CSV ونسخها'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          const SizedBox(height: 8),
          Text('عدد الأحداث المطابقة: $_totalCount'),
          if (!_busy && _items.isEmpty && _error == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد أحداث ضمن هذا النطاق.')),
            ),
          for (final item in _items)
            Card(
              child: ExpansionTile(
                leading: const Icon(Icons.history),
                title: Text(item['action']?.toString() ?? 'عملية إدارية'),
                subtitle: Text(
                  '${item['createdAt'] ?? ''} • ${item['actorEmail'] ?? item['actorUserId'] ?? 'منفذ غير معروف'}',
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: SelectableText(
                      'الأكاديمية: ${item['academyId'] ?? 'عام'}\n'
                      'نوع المورد: ${item['resourceType'] ?? '-'}\n'
                      'معرّف المورد: ${item['resourceId'] ?? '-'}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: SelectableText('البيانات الوصفية:\n${_metadataText(item['metadataJson'])}'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _busy || _page <= 1
                    ? null
                    : () { setState(() => _page--); _load(); },
                icon: const Icon(Icons.chevron_right),
                label: const Text('الأحدث'),
              ),
              const SizedBox(width: 12),
              Text('صفحة $_page'),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _busy || _page * _pageSize >= _totalCount
                    ? null
                    : () { setState(() => _page++); _load(); },
                icon: const Icon(Icons.chevron_left),
                label: const Text('الأقدم'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _academyId = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _userEmail = TextEditingController();
  final _userPassword = TextEditingController();
  final _userAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _commissionCreatorId = TextEditingController();
  final _commissionCountry = TextEditingController();
  final _commissionBasisPoints = TextEditingController(text: '1500');
  final _providerCountry = TextEditingController();
  final _providerCurrency = TextEditingController(text: 'USD');
  final _billingPlanKey = TextEditingController();
  final _billingPlanNameAr = TextEditingController();
  final _billingPlanNameEn = TextEditingController();
  final _billingPlanId = TextEditingController();
  final _billingPriceCountry = TextEditingController();
  final _billingPriceCurrency = TextEditingController(text: 'USD');
  final _billingPriceAmountMinor = TextEditingController();
  final _billingPriceReason = TextEditingController();
  String _billingInterval = 'monthly';
  String _billingPriceProvider = 'web';
  String _commissionProductType = 'course';
  String _sandboxProviderStatus = 'disabled';
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _membershipRole = 'student';
  int _courseVersion = 1;
  bool _busy = false;
  String? _message;
  late Future<Catalogue> _adminCatalogue;

  @override
  void initState() {
    super.initState();
    _adminCatalogue = _loadAdminCatalogue();
  }

  Future<Catalogue> _loadAdminCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الإدارة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return Catalogue.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  @override
  void dispose() {
    for (final controller in [
      _academyId, _academyAr, _academyEn, _userEmail, _userPassword,
      _userAcademy, _courseId, _courseTitleAr, _courseTitleEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _commissionCreatorId, _commissionCountry, _commissionBasisPoints,
      _providerCountry, _providerCurrency,
      _billingPlanKey, _billingPlanNameAr, _billingPlanNameEn, _billingPlanId,
      _billingPriceCountry, _billingPriceCurrency, _billingPriceAmountMinor, _billingPriceReason,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBillingPlan() => _run(() async {
    final key = _billingPlanKey.text.trim().toLowerCase();
    final nameAr = _billingPlanNameAr.text.trim();
    final nameEn = _billingPlanNameEn.text.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(key)) {
      throw Exception('مفتاح الخطة يجب أن يكون من 2 إلى 64 حرفاً لاتينياً أو رقماً أو - أو _.');
    }
    if (nameAr.length < 2 || nameEn.length < 2) {
      throw Exception('أدخل اسم الخطة بالعربية والإنجليزية.');
    }
    final result = await _post('/api/v1/admin/billing/plans', {
      'planKey': key,
      'displayName': {'ar': nameAr, 'en': nameEn},
      'billingInterval': _billingInterval,
    });
    _billingPlanId.text = result['id']?.toString() ?? '';
    if (mounted) setState(() => _message =
        'تم إنشاء الخطة. معرّفها: ${_billingPlanId.text}. استخدمه لتحديد أسعار البلدان والعملات.');
  });

  Future<void> _saveBillingPrice() => _run(() async {
    final planId = _billingPlanId.text.trim();
    final country = _billingPriceCountry.text.trim().toUpperCase();
    final currency = _billingPriceCurrency.text.trim().toUpperCase();
    final amount = int.tryParse(_billingPriceAmountMinor.text.trim());
    final reason = _billingPriceReason.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(planId)) throw Exception('أدخل معرّف خطة UUID صحيحاً.');
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
    }
    if (amount == null || amount < 0) throw Exception('أدخل السعر بأصغر وحدة للعملة.');
    if (reason.length < 3 || reason.length > 500) {
      throw Exception('اكتب سبب تغيير السعر (3 إلى 500 محرف).');
    }
    await _post('/api/v1/admin/billing/plans/$planId/prices', {
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'amountMinor': amount,
      'provider': _billingPriceProvider,
      'providerProductId': null,
      'reason': reason,
    });
    if (mounted) setState(() => _message =
        'تم حفظ السعر: $amount بوحدات العملة الصغرى من $currency' +
        (country.isEmpty ? ' (افتراضي).' : ' — $country.'));
  });

  Future<void> _saveCommissionRule() => _run(() async {
    final rawCreatorId = _commissionCreatorId.text.trim();
    final creatorId = rawCreatorId.isEmpty ? null : rawCreatorId;
    if (creatorId != null && !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(creatorId)) {
      throw Exception('معرّف المدرس يجب أن يكون UUID صحيحاً أو يترك فارغاً كقاعدة عامة.');
    }
    final basisPoints = int.tryParse(_commissionBasisPoints.text.trim());
    if (basisPoints == null || basisPoints < 0 || basisPoints > 10000) {
      throw Exception('أدخل نسبة عمولة بين 0 و10000 نقطة أساس.');
    }
    await _post('/api/v1/admin/billing/commission-rules', {
      'creatorProfileId': creatorId,
      'countryCode': _commissionCountry.text.trim().isEmpty
          ? null : _commissionCountry.text.trim().toUpperCase(),
      'productType': _commissionProductType,
      'commissionBasisPoints': basisPoints,
    });
    if (mounted) setState(() => _message =
        'تم حفظ قاعدة العمولة: ${(basisPoints / 100).toStringAsFixed(2)}%');
  });

  Future<void> _saveSandboxProvider() => _run(() async {
    final country = _providerCountry.text.trim().toUpperCase();
    final currency = _providerCurrency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف مثل USD أو TRY.');
    }
    final result = await _post('/api/v1/admin/billing/providers', {
      'providerKey': 'sandbox',
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'environment': 'sandbox',
      'status': _sandboxProviderStatus,
      'credentialsSecretReference': null,
      'capabilities': {
        'checkout': true,
        'refunds': true,
        'payouts': false,
        'mode': 'simulated_only',
      },
    });
    if (mounted) setState(() => _message =
        'تم حفظ إعداد sandbox للبلد ${country.isEmpty ? 'الافتراضي' : country} والعملة $currency. لا توجد حركة أموال حقيقية. الحالة: ${result['status']}');
  });

  Future<void> _createAcademy() => _run(() async {
    final result = await _post('/api/v1/admin/academies', {
      'id': _academyId.text.trim(),
      'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
      'stage': _stage,
      'registrationMode': _registrationMode,
    });
    if (mounted) setState(() {
      _message = 'تم إنشاء الأكاديمية ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createUser() => _run(() async {
    final result = await _post('/api/v1/admin/users', {
      'email': _userEmail.text.trim(),
      'password': _userPassword.text,
      'academyId': _userAcademy.text.trim(),
      'role': _membershipRole,
      'status': 'active',
    });
    if (mounted) setState(() => _message = 'تم إنشاء الحساب ${result['email']} بدور ${result['academyRole']}');
  });

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim();
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': '', 'en': ''},
      'academic': {
        'stage': _stage,
        'gradeOrYear': null,
        'subjectId': id,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    });
    _courseVersion = result['contentVersion'] as int? ?? 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء الدورة ${result['id']} كمسودة خاصة';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createLevel() => _run(() async {
    final levelId = _levelId.text.trim();
    final result = await _post(
      '/api/v1/admin/academies/${_academyId.text.trim()}/courses/${_courseId.text.trim()}/levels',
      {
        'expectedCourseVersion': _courseVersion,
        'level': {
          'schemaVersion': '1.0.0',
          'documentType': 'level',
          'id': levelId,
          'courseId': _courseId.text.trim(),
          'title': {'ar': _levelTitleAr.text.trim(), 'en': _levelTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'units': [
            {
              'id': '${levelId}-unit-01',
              'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
              'order': 1000,
              'lessons': [],
            }
          ],
          'assessments': [],
          'liveSessions': [],
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        },
      },
    );
    _courseVersion += 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء المستوى ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Widget _field(TextEditingController controller, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إدارة الأكاديميات والمناهج')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _section('خطط اشتراك المنصة وأسعارها', [
                const Text(
                  'المدير العام وحده يستطيع إنشاء الخطط وتحديد أسعارها. تحفظ الأسعار بحسب البلد والعملة ومزود المتجر. استخدم أصغر وحدة للعملة (مثلاً 1000 = 10.00 في العملات ذات منزلتين عشريتين).',
                ),
                _field(_billingPlanKey, 'مفتاح الخطة (مثل learner_monthly)'),
                _field(_billingPlanNameAr, 'اسم الخطة بالعربية'),
                _field(_billingPlanNameEn, 'اسم الخطة بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _billingInterval,
                  decoration: const InputDecoration(labelText: 'دورية الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('شهري')),
                    DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
                    DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingInterval = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createBillingPlan,
                  icon: const Icon(Icons.add_card),
                  label: const Text('إنشاء خطة اشتراك'),
                ),
                _field(_billingPlanId, 'معرّف الخطة UUID (يُملأ بعد الإنشاء)'),
                _field(_billingPriceCountry, 'رمز البلد (اختياري — اتركه عاماً إن لزم)'),
                _field(_billingPriceCurrency, 'رمز العملة (3 أحرف)'),
                _field(_billingPriceAmountMinor, 'السعر بأصغر وحدة للعملة', keyboard: TextInputType.number),
                _field(_billingPriceReason, 'سبب إنشاء السعر أو تغييره'),
                DropdownButtonFormField<String>(
                  value: _billingPriceProvider,
                  decoration: const InputDecoration(labelText: 'قناة الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'web', child: Text('الويب')),
                    DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
                    DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
                    DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingPriceProvider = value ?? 'web'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveBillingPrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر الخطة'),
                ),
              ]),
              _section('إعدادات مزودي الدفع حسب الدولة', [
                const Text('استعرض مزودي الدفع وإعداداتهم حسب الدولة والعملة والبيئة والحالة. لا تعرض هذه الشاشة أي أسرار أو بيانات اعتماد حساسة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPaymentProvidersPage(),
                  )),
                  icon: const Icon(Icons.account_balance_outlined),
                  label: const Text('فتح دليل مزودي الدفع'),
                ),
              ]),
              _section('إعدادات مزودي الدفع حسب الدولة', [
                const Text('استعرض مزودي الدفع وإعداداتهم حسب الدولة والعملة والبيئة والحالة. لا تعرض هذه الشاشة أي أسرار أو بيانات اعتماد حساسة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPaymentProvidersPage(),
                  )),
                  icon: const Icon(Icons.account_balance_outlined),
                  label: const Text('فتح دليل مزودي الدفع'),
                ),
              ]),
              _section('مطابقة دفتر المدفوعات', [
                const Text('اكتشف حالات عدم الاتساق بين معاملات الدفع وعمولات المدرسين ومراجع مزودي الدفع والاستردادات.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminBillingReconciliationPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('فتح تقرير المطابقة'),
                ),
              ]),
              _section('المعاملات المالية', [
                const Text('استعرض سجل معاملات السوق مع تصفية حسب حالة الدفع والعملة ومراجعة مراجع المزود والمبالغ المستردة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPaymentTransactionsPage(),
                  )),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('فتح سجل المعاملات المالية'),
                ),
              ]),
              _section('طلبات سحب المدرسين', [
                const Text('راجع طلبات السحب وحدث حالتها. لا تؤكد الدفع إلا بعد تنفيذ التحويل خارج المنصة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPayoutReviewPage(),
                  )),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('مراجعة طلبات السحب'),
                ),
              ]),
              _section('سجل التدقيق الإداري', [
                const Text('تتبّع عمليات الإدارة مع تصفية حسب الأكاديمية ونوع العملية، مع إظهار هوية المنفذ والبيانات المرتبطة بالحدث.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminAuditLogPage(),
                  )),
                  icon: const Icon(Icons.history),
                  label: const Text('فتح سجل التدقيق'),
                ),
              ]),
              _section('السوق التعليمي: العمولات ومزود الدفع التجريبي', [
                const Text(
                  'اضبط عمولة المنصة حسب نوع المنتج والبلد أو المدرس. اترك البلد ومعرّف المدرس فارغين لتكوين قاعدة عامة. النسبة بالنقاط الأساسية: 1500 = 15%.',
                ),
                _field(_commissionCreatorId, 'معرّف مساحة المدرس (اختياري — UUID)'),
                _field(_commissionCountry, 'رمز الدولة (اختياري — حرفان مثل SY أو TR)'),
                DropdownButtonFormField<String>(
                  value: _commissionProductType,
                  decoration: const InputDecoration(labelText: 'نوع المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'course', child: Text('دورة')),
                    DropdownMenuItem(value: 'subscription', child: Text('اشتراك')),
                    DropdownMenuItem(value: 'live_session', child: Text('جلسة مباشرة')),
                    DropdownMenuItem(value: 'digital_resource', child: Text('مورد رقمي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _commissionProductType = value ?? 'course'),
                ),
                const SizedBox(height: 12),
                _field(_commissionBasisPoints, 'العمولة بالنقاط الأساسية (0 إلى 10000)'),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveCommissionRule,
                  icon: const Icon(Icons.percent),
                  label: const Text('حفظ قاعدة العمولة'),
                ),
                const Divider(height: 28),
                const Text(
                  'تهيئة الدفع التجريبي فقط. هذا لا يفعّل أي مزود دفع حقيقي ولا ينفّذ تحويلات مالية.',
                ),
                _field(_providerCountry, 'رمز الدولة (اختياري)'),
                _field(_providerCurrency, 'رمز العملة (3 أحرف)'),
                DropdownButtonFormField<String>(
                  value: _sandboxProviderStatus,
                  decoration: const InputDecoration(labelText: 'حالة sandbox'),
                  items: const [
                    DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                    DropdownMenuItem(value: 'active', child: Text('مفعّل للاختبار المحاكى')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _sandboxProviderStatus = value ?? 'disabled'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveSandboxProvider,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('حفظ إعداد الدفع التجريبي'),
                ),
              ]),
              _section('اعتماد ملفات المدرّسين المستقلين', [
                const Text('راجع الملفات التعريفية للمدرّسين المستقلين واعتمدها قبل ظهورها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const EducatorProfileReviewPage(),
                  )),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('مراجعة ملفات المدرّسين'),
                ),
              ]),
              _section('طلبات المدرسين وصناع المحتوى', [
                const Text('راجع طلبات إنشاء مساحات المدرسين المستقلين وقنوات المحتوى قبل تفعيلها.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorWorkspaceReviewPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('مراجعة طلبات مساحات المدرسين'),
                ),
              ]),
              _section('مراجعة الدورات والقوائم المستقلة', [
                const Text('راجع الدورات وقوائم YouTube التي أرسلها المدرسون وصناع المحتوى قبل نشرها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorContentReviewPage(),
                  )),
                  icon: const Icon(Icons.rate_review_outlined),
                  label: const Text('مراجعة الدورات والقوائم التعليمية'),
                ),
              ]),
              _section('المحتوى الحالي وإدارته', [
                FutureBuilder<Catalogue>(
                  future: _adminCatalogue,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Text('تعذر تحميل المحتوى: ${snapshot.error}');
                    }
                    final catalogue = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${catalogue.academies.length} أكاديمية • ${catalogue.courses.length} دورة'),
                        const SizedBox(height: 8),
                        for (final course in catalogue.courses)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                            subtitle: Text('${course['academyId']} • ${course['status']} • ${course['reviewStatus']}'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(
                                academyId: course['academyId'].toString(),
                                courseId: course['id'].toString(),
                              ),
                            )),
                          ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _adminCatalogue = _loadAdminCatalogue()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث الفهرس'),
                ),
              ]),
              _section('1. إنشاء أكاديمية', [
                _field(_academyId, 'معرّف الأكاديمية (مثال: languages)'),
                _field(_academyAr, 'اسم الأكاديمية بالعربية'),
                _field(_academyEn, 'اسم الأكاديمية بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _stage,
                  decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                  items: const [
                    DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                    DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                    DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                    DropdownMenuItem(value: 'professional', child: Text('الدورات المهنية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _registrationMode,
                  decoration: const InputDecoration(labelText: 'سياسة التسجيل'),
                  items: const [
                    DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                    DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                    DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _registrationMode = value ?? 'approval'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createAcademy, child: const Text('إنشاء الأكاديمية')),
              ]),
              _section('2. إنشاء حساب وإسناده إلى أكاديمية', [
                _field(_userEmail, 'البريد الإلكتروني'),
                _field(_userPassword, 'كلمة مرور مؤقتة (12 محرفاً على الأقل)', secret: true),
                _field(_userAcademy, 'معرّف الأكاديمية'),
                DropdownButtonFormField<String>(
                  value: _membershipRole,
                  decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                    DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _membershipRole = value ?? _membershipRole),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createUser, child: const Text('إنشاء الحساب')),
              ]),
              _section('3. إنشاء دورة', [
                _field(_courseId, 'معرّف الدورة'),
                _field(_courseTitleAr, 'اسم الدورة بالعربية'),
                _field(_courseTitleEn, 'اسم الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                Text('إصدار الدورة المتوقع: $_courseVersion'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createLevel, child: const Text('إنشاء المستوى')),
              ]),
              if (_busy) const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              if (_message != null)
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_message!),
                )),
            ],
          ),
        ),
      );
}



class _LearningMetric extends StatelessWidget {
  const _LearningMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      );
}

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({super.key});

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  Map<String, String> _courseTitles = {};
  String? _certificateRequestingFor;
  late Future<List<Map<String, dynamic>>> _certificates;
  bool _recommendationsLoading = false;
  bool _recommendationsLoaded = false;
  List<Map<String, dynamic>> _recommendations = [];
  String? _recommendationError;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل شهاداتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الشهادات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدورات غير صحيحة');
    final enrollments = decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        titles[key] = _localizedText(course['title']) ?? course['id'].toString();
      }
      if (mounted) setState(() => _courseTitles = titles);
    } catch (_) {
      // Progress remains available even if the public catalogue is temporarily offline.
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    final refreshed = _loadEnrollments();
    final refreshedCertificates = _loadCertificates();
    setState(() {
      _enrollments = refreshed;
      _certificates = refreshedCertificates;
    });
    await Future.wait([refreshed, refreshedCertificates]);
  }

  Future<void> _openCertificate(Map<String, dynamic> certificate) async {
    final number = certificate['certificateNumber']?.toString();
    if (number == null || number.isEmpty || certificate['status'] != 'issued') return;

    final uri = buildCertificatePageUri(
      apiUrl: apiBaseUrl,
      certificateNumber: number,
      pageUrl: certificatePageBaseUrl,
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من نشر certificate.html بجانب واجهة المنصة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من إعدادات المتصفح.')),
        );
      }
    }
  }

  Future<void> _requestCertificate(Map<String, dynamic> enrollment) async {
    final enrollmentId = enrollment['enrollmentId']?.toString();
    final academyId = enrollment['academyId']?.toString();
    final courseId = enrollment['courseId']?.toString();
    if (enrollmentId == null || academyId == null || courseId == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    setState(() => _certificateRequestingFor = enrollmentId);
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/certificate',
      ).replace(queryParameters: {'academyId': academyId, 'courseId': courseId});
      final response = await http.post(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'course_not_completed' => 'أكمل جميع الدروس المنشورة في الدورة أولاً.',
          'course_has_no_published_lessons' => 'لا توجد دروس منشورة مؤهلة لإصدار شهادة.',
          'course_has_no_published_levels' => 'لا توجد مستويات منشورة في هذه الدورة.',
          'published_level_unavailable' => 'تعذر التحقق من أحد مستويات الدورة المنشورة.',
          'certificate_revoked' => 'هذه الشهادة ملغاة. يرجى التواصل مع إدارة الأكاديمية.',
          _ => 'تعذر إصدار الشهادة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final certificate = Map<String, dynamic>.from(decoded);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.workspace_premium_outlined, size: 42),
          title: const Text('شهادة إتمام الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تم التحقق من إكمال جميع الدروس المنشورة.'),
              const SizedBox(height: 12),
              const Text('رقم الشهادة'),
              SelectableText(
                certificate['certificateNumber']?.toString() ?? '-',
                style: Theme.of(dialogContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('تاريخ الإصدار: ${_formatLearningActivity(certificate['issuedAt'].toString())}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (mounted) {
        try {
          await _refresh();
        } catch (_) {
          // Certificate issuance succeeded; a dashboard refresh can be retried separately.
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _certificateRequestingFor = null);
    }
  }

  Future<void> _requestCourseRecommendations() async {
    final goalController = TextEditingController();
    final interestsController = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتشف دورات تناسب هدفك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalController,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'ما الذي تريد تعلمه؟',
                hintText: 'مثال: تعلم تطوير تطبيقات الهاتف',
                helperText: 'لا تكتب اسمك أو بريدك أو أي معلومات شخصية.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: interestsController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'اهتمامات إضافية (اختياري)',
                hintText: 'برمجة، تصميم، قواعد بيانات',
              helperText: 'اكتب موضوعات تعليمية فقط، دون بيانات شخصية.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final goal = goalController.text.trim();
              if (goal.length >= 2) {
                Navigator.of(dialogContext).pop({
                  'goal': goal,
                  'interests': interestsController.text.trim(),
                });
              }
            },
            child: const Text('ابحث عن دورات'),
          ),
        ],
      ),
    );
    goalController.dispose();
    interestsController.dispose();
    if (request == null || !mounted) return;

    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    final interests = (request['interests'] ?? '')
        .split(RegExp(r'[,،;；]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value.length <= 100)
        .take(20)
        .toList();

    setState(() {
      _recommendationsLoading = true;
      _recommendationError = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/recommendations/courses'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({
          'goal': request['goal'],
          'interests': interests,
          'learnerLevel': 'unknown',
          'locale': 'ar',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        final message = switch (response.statusCode) {
          429 => 'وصلت إلى حد طلبات الاقتراح. حاول بعد دقيقة.',
          503 => 'خدمة الاقتراحات غير مفعّلة حالياً.',
          _ => 'تعذر الحصول على الاقتراحات (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['recommendations'] is! List) {
        throw const FormatException('صيغة اقتراحات الدورات غير صحيحة');
      }
      final recommendations = (decoded['recommendations'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _recommendations = recommendations;
          _recommendationsLoaded = true;
          _recommendationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recommendations = [];
          _recommendationsLoaded = false;
          _recommendationError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _recommendationsLoading = false);
    }
  }

  String _enrollmentStatusLabel(String? status) => switch (status) {
    'active' => 'نشطة',
    'completed' => 'مكتملة',
    'pending' => 'بانتظار الموافقة',
    'cancelled' => 'ملغاة',
    'expired' => 'منتهية',
    _ => status ?? 'غير محددة',
  };

  String _formatLearningActivity(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    final date = '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعلمي ودوراتي'),
            actions: [
              IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _enrollments,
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
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(snapshot.error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final items = [...(snapshot.data ?? const <Map<String, dynamic>>[])];
              items.sort((a, b) {
                final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(aDate ?? DateTime.fromMillisecondsSinceEpoch(0));
              });
              final completedCourses = items.where((item) => item['status'] == 'completed').length;
              final totalTracked = items.fold<int>(0, (sum, item) =>
                  sum + ((item['trackedLessons'] as num?)?.toInt() ?? 0));
              final totalCompleted = items.fold<int>(0, (sum, item) =>
                  sum + ((item['completedLessons'] as num?)?.toInt() ?? 0));
              final overallProgress = calculateWeightedLearningProgress(items);
              return RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length + (items.isEmpty ? 4 : 3),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ملخص رحلتك التعليمية',
                                  style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 20,
                                runSpacing: 12,
                                children: [
                                  _LearningMetric(label: 'الدورات', value: '${items.length}', icon: Icons.menu_book_outlined),
                                  _LearningMetric(label: 'دورات مكتملة', value: '${completedCourses}', icon: Icons.verified_outlined),
                                  _LearningMetric(label: 'الدروس المكتملة', value: '${totalCompleted} / ${totalTracked}', icon: Icons.task_alt_outlined),
                                  _LearningMetric(label: 'متوسط التقدم', value: '${overallProgress.toStringAsFixed(0)}%', icon: Icons.trending_up),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return FutureBuilder<List<Map<String, dynamic>>>(
                        future: _certificates,
                        builder: (context, certificateSnapshot) {
                          if (certificateSnapshot.hasError) {
                            return Card(child: ListTile(
                              leading: const Icon(Icons.workspace_premium_outlined),
                              title: const Text('شهاداتي'),
                              subtitle: Text(certificateSnapshot.error.toString()),
                              trailing: IconButton(
                                tooltip: 'إعادة تحميل الشهادات',
                                onPressed: () => setState(() => _certificates = _loadCertificates()),
                                icon: const Icon(Icons.refresh),
                              ),
                            ));
                          }
                          final certificates = certificateSnapshot.data ?? const [];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  if (certificateSnapshot.connectionState == ConnectionState.waiting)
                                    const LinearProgressIndicator()
                                  else if (certificates.isEmpty)
                                    const Text('ستظهر هنا شهادات الدورات التي أكملتها وأُصدرت لك.')
                                  else
                                    ...certificates.map((certificate) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(certificate['status'] == 'issued'
                                          ? Icons.verified_outlined : Icons.gpp_bad_outlined),
                                      title: SelectableText(certificate['certificateNumber']?.toString() ?? '-'),
                                      subtitle: Text('الدورة: ${_courseTitles['${certificate['academyId']}:${certificate['courseId']}'] ?? certificate['courseId']} • ${_formatLearningActivity(certificate['issuedAt']?.toString() ?? '')}'),
                                      trailing: certificate['status'] == 'issued'
                                          ? IconButton(
                                              tooltip: 'عرض الشهادة وطباعتها',
                                              onPressed: () => _openCertificate(certificate),
                                              icon: const Icon(Icons.open_in_new),
                                            )
                                          : const Text('ملغاة'),
                                    )),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    }
                    if (index == 2) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'اقتراحات تناسب أهدافك',
                                      style: Theme.of(context).textTheme.titleLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'طلب اقتراحات جديدة',
                                    onPressed: _recommendationsLoading
                                        ? null
                                        : _requestCourseRecommendations,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('اكتب هدفك التعليمي لنرتب لك الدورات المنشورة والمعتمدة الأقرب إليه.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _recommendationsLoading
                                    ? null
                                    : _requestCourseRecommendations,
                                icon: _recommendationsLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lightbulb_outline),
                                label: Text(_recommendationsLoading
                                    ? 'جارٍ البحث...'
                                    : 'اقترح لي دورات'),
                              ),
                              if (_recommendationError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _recommendationError!,
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                ),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const Divider(height: 24),
                                ..._recommendations.map((recommendation) {
                                  final academyId = recommendation['academyId']?.toString() ?? '';
                                  final courseId = recommendation['courseId']?.toString() ?? '';
                                  final title = _courseTitles['$academyId:$courseId'] ?? courseId;
                                  final score = (recommendation['score'] as num?)?.toInt() ?? 0;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                    title: Text(title),
                                    subtitle: Text(recommendation['rationale']?.toString() ?? ''),
                                    trailing: Text('$score%'),
                                    onTap: academyId.isEmpty || courseId.isEmpty
                                        ? null
                                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                              builder: (_) => CourseDetailPage(
                                                academyId: academyId,
                                                courseId: courseId,
                                              ),
                                            )),
                                  );
                                }),
                              ] else if (!_recommendationsLoading && _recommendationError == null) ...[
                                const SizedBox(height: 8),
                                Text(_recommendationsLoaded
                                    ? 'لا توجد دورات عامة منشورة ومعتمدة مناسبة في الفهرس حالياً.'
                                    : 'ستظهر الاقتراحات هنا بعد طلبها.'),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return const Card(child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لم تسجل في أي دورة بعد. تصفح الأكاديميات لاختيار دورتك الأولى.'),
                      ));
                    }
                    final item = items[index - 3];
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final completed = item['completedLessons'] ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _courseTitles['${item['academyId']}:${item['courseId']}']
                                  ?? item['courseId']?.toString()
                                  ?? 'دورة تعليمية',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('الأكاديمية: ${item['academyId'] ?? '-'}'),
                            Text('الحالة: ${_enrollmentStatusLabel(item['status']?.toString())}'),
                            if (item['lastActivityAt'] != null)
                              Text(
                                'آخر نشاط: ${_formatLearningActivity(item['lastActivityAt'].toString())}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0.0, 1.0),
                                      minHeight: 9,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text('${progress.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('الدروس المكتملة: $completed من $tracked درساً تم تتبعه'),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: canContinueEnrollment(item)
                                  ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                                        builder: (_) => CourseDetailPage(
                                          academyId: item['academyId'].toString(),
                                          courseId: item['courseId'].toString(),
                                        ),
                                      ))
                                  : null,
                              icon: const Icon(Icons.play_arrow),
                              label: Text(canContinueEnrollment(item)
                                  ? 'متابعة التعلم'
                                  : 'التعلم غير متاح لهذه الحالة'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: !canRequestEnrollmentCertificate(item)
                                  || _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? null
                                  : () => _requestCertificate(item),
                              icon: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.workspace_premium_outlined),
                              label: const Text('طلب شهادة الإتمام'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
}
),'');
    final courseId=id.isEmpty?'course_'+DateTime.now().microsecondsSinceEpoch.toString():id;
    final document={
      'schemaVersion':'1.0.0','documentType':'course','id':courseId,
      'slug':courseId.replaceAll('_','-'),
      'title':{'ar':title,'en':title},
      'description':{'ar':_courseDescription.text.trim(),'en':_courseDescription.text.trim()},
      'academic':{'stage':'professional','gradeOrYear':null,'subjectId':courseId,
        'specialtyId':null,'qualificationLevel':null,'jurisdiction':null},
      'delivery':{'mode':'self_paced','liveProvider':null},
      'status':'draft','visibility':'private','language':'ar',
      'supportedLanguages':['ar','en'],'levelRefs':[],'assessments':[],
      'instructorIds':[],'mediaPolicy':{'streamingOnly':true,'allowDownload':false,'watermark':true},
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
      'contentVersion':1,
    };
    await _request('POST','/api/v1/creator/courses',body:{'courseDocument':document},accepted:{201});
    _courseTitle.clear();_courseDescription.clear();
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _loadLevels(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/levels');
    if(mounted)setState(()=>_levels=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _createLevel()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_levelTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId='level_'+DateTime.now().microsecondsSinceEpoch.toString();
    final document={
      'schemaVersion':'1.0.0','documentType':'level','id':levelId,'courseId':courseId,
      'title':{'ar':title,'en':title},
      'description':{'ar':'','en':''},
      'units':[{'id':'unit_01','title':{'ar':'الوحدة الأولى','en':'Unit 1'},'order':0,'lessons':[]}],
      'assessments':[],'liveSessions':[],
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
    };
    await _request('POST','/api/v1/creator/courses/$courseId/levels',body:{'levelDocument':document},accepted:{201});
    _levelTitle.clear();await _loadLevels(courseId);
  });
  Future<void> _createLesson()=>_perform(() async {
    final courseId=_selectedCourseId, levelId=_selectedLevelId;
    if(courseId==null||levelId==null)throw Exception('اختر دورة ومستوى أولاً.');
    final selected=_levels.firstWhere((level)=>level['id'].toString()==levelId);
    final expectedVersion=(selected['version'] as num?)?.toInt()??1;
    final document=Map<String,dynamic>.from(jsonDecode(jsonEncode(selected)) as Map);
    final units=(document['units'] as List? ?? []);
    if(units.isEmpty)throw Exception('أضف وحدة إلى المستوى أولاً.');
    final unit=Map<String,dynamic>.from(units.first as Map);
    final lessons=(unit['lessons'] as List? ?? []).toList();
    final title=_lessonTitle.text.trim(), body=_lessonBody.text.trim();
    if(title.length<2||body.isEmpty)throw Exception('أدخل عنوان الدرس ومحتواه.');
    lessons.add({
      'id':'lesson_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'order':lessons.length*1000,
      'status':'draft','contentVersion':1,
      'content':{'blocks':[{'type':'text','text':{'ar':body,'en':body}}]},
    });
    unit['lessons']=lessons;
    units[0]=unit;
    document['units']=units;
    await _request('PUT','/api/v1/creator/courses/$courseId/levels/$levelId',
      body:{'expectedVersion':expectedVersion,'levelDocument':document},accepted:{200});
    _lessonTitle.clear();_lessonBody.clear();await _loadLevels(courseId);
  });
  Future<void> _submitCourse(Map<String,dynamic> course)=>_perform(() async {
    await _request('POST','/api/v1/creator/courses/'+course['id'].toString()+'/submit',body:{},accepted:{200});
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _linkChannel()=>_perform(() async {
    await _request('POST','/api/v1/creator/channels/youtube',body:{
      'externalChannelId':_channelId.text.trim(),'channelTitle':_channelTitle.text.trim(),
      'channelUrl':_channelUrl.text.trim()},accepted:{201});
    _channelId.clear();_channelTitle.clear();_channelUrl.clear();
    final r=await _request('GET','/api/v1/creator/channels');
    if(mounted)setState(()=>_channels=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _createPlaylist()=>_perform(() async {
    final created=await _request('POST','/api/v1/creator/playlists',body:{
      'title':_playlistTitle.text.trim(),'description':_playlistDescription.text.trim(),
      'sourceUrl':_playlistUrl.text.trim()},accepted:{201});
    _playlistTitle.clear();_playlistDescription.clear();_playlistUrl.clear();
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState((){
      _playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      _selectedPlaylistId=created['id']?.toString();_playlistItems=[];
    });
  });
  Future<void> _loadItems(String id) async {
    final r=await _request('GET','/api/v1/creator/playlists/$id/items');
    if(mounted)setState(()=>_playlistItems=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _addVideo()=>_perform(() async {
    final id=_selectedPlaylistId;if(id==null)return;
    await _request('POST','/api/v1/creator/playlists/$id/items',body:{
      'videoUrl':_videoUrl.text.trim(),'title':_videoTitle.text.trim(),
      'description':_videoDescription.text.trim()},accepted:{201});
    _videoUrl.clear();_videoTitle.clear();_videoDescription.clear();await _loadItems(id);
  });
  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final id=_selectedPlaylistId;
    if(id==null)return;
    final target=index+delta;
    if(target<0||target>=_playlistItems.length)return;
    final reordered=List<Map<String,dynamic>>.from(_playlistItems);
    final moved=reordered.removeAt(index);
    reordered.insert(target,moved);
    await _request('PUT','/api/v1/creator/playlists/$id/items/order',body:{
      'itemIds':reordered.map((item)=>item['id'].toString()).toList()
    },accepted:{204});
    await _loadItems(id);
  });
  Future<void> _submit(Map<String,dynamic> p)=>_perform(() async {
    await _request('POST','/api/v1/creator/playlists/'+p['id'].toString()+'/submit',body:{},accepted:{200});
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState(()=>_playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Widget _field(TextEditingController c,String label,{String? hint})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,decoration:InputDecoration(labelText:label,hintText:hint,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مساحة المدرس وصانع المحتوى'),
        actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(_workspace==null)...[
          const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
          _field(_educatorName,'الاسم الذي سيظهر للطلاب'),
          _field(_educatorBio,'نبذة تعريفية'),
          FilledButton.icon(onPressed:_busy?null:_saveEducatorProfile,
            icon:const Icon(Icons.person_add_alt_1),label:const Text('حفظ الملف التعريفي')),
          const Divider(height:28),
          const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
          const SizedBox(height:12),_field(_slug,'اسم الرابط العام',hint:'instructor-name'),
          FilledButton.icon(onPressed:_busy?null:_createWorkspace,
            icon:const Icon(Icons.add_business_outlined),label:const Text('إنشاء مساحة المدرس')),
        ]else...[
          Card(child:ListTile(leading:const Icon(Icons.storefront_outlined),
            title:Text(_workspace!['publicSlug']?.toString()??'مساحة صانع المحتوى'),
            subtitle:Text('الحالة: '+(_workspace!['status']?.toString()??'—')))),
          const SizedBox(height:16),
          Text('قنوات YouTube المرتبطة',style:Theme.of(context).textTheme.titleLarge),
          if(_channels.isEmpty)const Text('لم تربط قناة بعد.'),
          for(final ch in _channels)Card(child:ListTile(
            leading:const Icon(Icons.smart_display_outlined),
            title:Text(ch['channelTitle']?.toString()??'قناة YouTube'),
            subtitle:Text(ch['channelUrl']?.toString()??''))),
          _field(_channelTitle,'اسم القناة'),_field(_channelId,'معرّف القناة على YouTube'),
          _field(_channelUrl,'رابط القناة',hint:'https://www.youtube.com/@yourchannel'),
          FilledButton.icon(onPressed:_busy?null:_linkChannel,
            icon:const Icon(Icons.link),label:const Text('ربط قناة YouTube')),
          const Divider(height:32),
          Text('قوائم الدروس التعليمية',style:Theme.of(context).textTheme.titleLarge),
          _field(_playlistTitle,'عنوان قائمة الدروس'),_field(_playlistDescription,'وصف القائمة'),
          _field(_playlistUrl,'رابط قائمة YouTube',hint:'https://www.youtube.com/playlist?list=...'),
          FilledButton.icon(onPressed:_busy?null:_createPlaylist,
            icon:const Icon(Icons.playlist_add),label:const Text('إضافة قائمة دروس')),
          if(_playlists.isEmpty)const Text('لم تضف أي قائمة بعد.'),
          for(final p in _playlists)Card(child:ListTile(
            selected:p['id']?.toString()==_selectedPlaylistId,
            leading:const Icon(Icons.video_library_outlined),
            title:Text(p['title']?.toString()??'قائمة تعليمية'),
            subtitle:Text((p['status']?.toString()??'draft')+' • '+(p['verificationStatus']?.toString()??'unverified')),
            onTap:_busy?null:()async{setState(()=>_selectedPlaylistId=p['id'].toString());await _loadItems(p['id'].toString());},
            trailing:p['status']=='draft'?IconButton(tooltip:'إرسال للمراجعة',
              onPressed:_busy?null:()=>_submit(p),icon:const Icon(Icons.send_outlined)):const Icon(Icons.lock_outline))),
          if(_selectedPlaylistId!=null)...[
            const Divider(height:32),
            Text('محتوى القائمة المختارة',style:Theme.of(context).textTheme.titleLarge),
            if(_playlistItems.isEmpty)const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
            for(var index=0;index<_playlistItems.length;index++)
              ListTile(
                leading:const Icon(Icons.play_circle_outline),
                title:Text(_playlistItems[index]['title']?.toString()??'درس فيديو'),
                subtitle:Text(_playlistItems[index]['canonicalUrl']?.toString()??''),
                trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[
                  IconButton(tooltip:'تحريك لأعلى',onPressed:_busy||index==0?null:()=>_moveItem(index,-1),icon:const Icon(Icons.arrow_upward)),
                  IconButton(tooltip:'تحريك لأسفل',onPressed:_busy||index==_playlistItems.length-1?null:()=>_moveItem(index,1),icon:const Icon(Icons.arrow_downward)),
                ]),
                onTap:(){final uri=Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString()??'');if(uri!=null)launchUrl(uri,mode:LaunchMode.externalApplication);}),
            _field(_videoTitle,'عنوان الفيديو'),_field(_videoUrl,'رابط فيديو YouTube'),
            _field(_videoDescription,'وصف الفيديو'),
            FilledButton.icon(onPressed:_busy?null:_addVideo,
              icon:const Icon(Icons.add_link),label:const Text('إضافة فيديو إلى القائمة')),
          ],
        ],
      ]),
    ));
}

).hasMatch(country)) {
        throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
      }
      if (currency.isNotEmpty && !RegExp(r'^[A-Z]{3}
  const AdminBillingReconciliationPage({super.key});
  @override
  State<AdminBillingReconciliationPage> createState() => _AdminBillingReconciliationPageState();
}

class _AdminBillingReconciliationPageState extends State<AdminBillingReconciliationPage> {
  Map<String, dynamic>? _report;
  String? _error;
  bool _busy = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/reconciliation?limit=100'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 30));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _report = Map<String, dynamic>.from(decoded as Map));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _metric(String title, dynamic value, IconData icon) => Card(
    child: ListTile(leading: Icon(icon), title: Text(title),
      trailing: Text('${value ?? 0}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
  );

  String _issueTitle(String type) => switch (type) {
    'captured_without_commission' => 'دفعة مسجلة دون قيد عمولة',
    'commission_without_payment' => 'قيد عمولة دون معاملة دفع',
    'duplicate_provider_transaction' => 'رقم معاملة مزود مكرر',
    'refund_over_gross' => 'المبلغ المسترد يتجاوز الإجمالي',
    _ => type,
  };

  @override
  Widget build(BuildContext context) {
    final issues = (_report?['issues'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مطابقة دفتر المدفوعات'), actions: [
        IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
      ]),
      body: _busy && _report == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                const Text('فحوصات داخلية للاتساق بين معاملات الدفع ودفتر عمولات المدرسين. لا تمثل هذه النتائج تأكيداً من مزود الدفع أو البنك.',
                  style: TextStyle(color: Colors.grey)),
                if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
                if (_report != null) ...[
                  _metric('دفعات دون قيد عمولة', _report!['capturedWithoutCommissionCount'], Icons.receipt_long),
                  _metric('عمولات دون معاملة دفع', _report!['commissionWithoutPaymentCount'], Icons.account_balance_wallet_outlined),
                  _metric('مراجع مزود مكررة', _report!['duplicateProviderTransactionCount'], Icons.content_copy),
                  _metric('قيود عمولة مكررة', _report!['duplicateCommissionEntryCount'], Icons.library_add_check_outlined),
                  _metric('توزيع عمولة غير متوازن', _report!['commissionSplitMismatchCount'], Icons.balance_outlined),
                  _metric('استردادات أعلى من الإجمالي', _report!['refundOverGrossCount'], Icons.warning_amber),
                  const SizedBox(height: 12),
                  Text('الحالات التي تحتاج مراجعة (${issues.length})', style: Theme.of(context).textTheme.titleMedium),
                  if (issues.isEmpty) const Card(child: ListTile(leading: Icon(Icons.check_circle_outline),
                    title: Text('لم تُكتشف حالات ضمن الفحوصات الحالية.'))),
                  ...issues.map((issue) => Card(child: ListTile(
                    leading: const Icon(Icons.report_gmailerrorred_outlined),
                    title: Text(_issueTitle('${issue['type'] ?? ''}')),
                    subtitle: Text([
                      if (issue['transactionId'] != null) 'المعاملة: ${issue['transactionId']}',
                      if (issue['providerKey'] != null) 'المزود: ${issue['providerKey']}',
                      if (issue['providerTransactionId'] != null) 'مرجع المزود: ${issue['providerTransactionId']}',
                      if (issue['currencyCode'] != null) 'العملة: ${issue['currencyCode']}',
                      if (issue['amountMinor'] != null) 'المبلغ بأصغر وحدة: ${issue['amountMinor']}',
                      if (issue['relatedCount'] != null) 'عدد السجلات: ${issue['relatedCount']}',
                    ].join(' • ')),
                  ))),
                  if (_report!['truncated'] == true)
                    const Padding(padding: EdgeInsets.all(8), child: Text('تم عرض أول 100 حالة فقط؛ استخدم واجهة API لرفع حد العرض حتى 500.')),
                ],
              ]),
            ),
    );
  }
}

class AdminPaymentTransactionsPage extends StatefulWidget {
  const AdminPaymentTransactionsPage({super.key});
  @override
  State<AdminPaymentTransactionsPage> createState() => _AdminPaymentTransactionsPageState();
}

class _AdminPaymentTransactionsPageState extends State<AdminPaymentTransactionsPage> {
  final _currency = TextEditingController();
  final _createdFrom = TextEditingController();
  final _createdTo = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  String? _status;
  String? _error;
  bool _busy = false;
  int _page = 1;
  int _totalCount = 0;
  static const int _pageSize = 25;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() {
    _currency.dispose();
    _createdFrom.dispose();
    _createdTo.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final nextPage = page ?? _page;
      final fromText = _createdFrom.text.trim();
      final toText = _createdTo.text.trim();
      final fromDate = fromText.isEmpty ? null : DateTime.tryParse(fromText);
      final toDate = toText.isEmpty ? null : DateTime.tryParse(toText);
      if ((fromText.isNotEmpty && fromDate == null) || (toText.isNotEmpty && toDate == null)) {
        throw Exception('أدخل التاريخ بصيغة ISO-8601 مثل 2026-12-01T00:00:00Z.');
      }
      if (fromDate != null && toDate != null &&
          (fromDate.toUtc().isAfter(toDate.toUtc()) ||
           toDate.toUtc().difference(fromDate.toUtc()) > const Duration(days: 366))) {
        throw Exception('نطاق التاريخ غير صحيح أو يتجاوز 366 يوماً.');
      }
      final query = <String, String>{
        'page': '$nextPage',
        'pageSize': '$_pageSize',
        if (_status != null) 'status': _status!,
        if (_currency.text.trim().isNotEmpty) 'currencyCode': _currency.text.trim().toUpperCase(),
        if (fromDate != null) 'createdFrom': fromDate.toUtc().toIso8601String(),
        if (toDate != null) 'createdTo': toDate.toUtc().toIso8601String(),
      };
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/transactions').replace(queryParameters: query),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      if (mounted) setState(() {
        _items = (data['items'] as List? ?? const []).whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
        _page = (data['page'] as num?)?.toInt() ?? nextPage;
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final fromText = _createdFrom.text.trim();
      final toText = _createdTo.text.trim();
      final fromDate = fromText.isEmpty ? null : DateTime.tryParse(fromText);
      final toDate = toText.isEmpty ? null : DateTime.tryParse(toText);
      if ((fromText.isNotEmpty && fromDate == null) || (toText.isNotEmpty && toDate == null)) {
        throw Exception('أدخل التاريخ بصيغة ISO-8601 صحيحة قبل التصدير.');
      }
      if (fromDate != null && toDate != null &&
          (fromDate.toUtc().isAfter(toDate.toUtc()) ||
           toDate.toUtc().difference(fromDate.toUtc()) > const Duration(days: 366))) {
        throw Exception('نطاق التاريخ غير صحيح أو يتجاوز 366 يوماً.');
      }
      final baseQuery = <String, String>{
        'pageSize': '100',
        if (_status != null) 'status': _status!,
        if (_currency.text.trim().isNotEmpty) 'currencyCode': _currency.text.trim().toUpperCase(),
        if (fromDate != null) 'createdFrom': fromDate.toUtc().toIso8601String(),
        if (toDate != null) 'createdTo': toDate.toUtc().toIso8601String(),
      };
      final all = <Map<String, dynamic>>[];
      int total = 0;
      for (var page = 1; page <= 50; page++) {
        final response = await http.get(
          Uri.parse('$apiBaseUrl/api/v1/admin/billing/transactions')
              .replace(queryParameters: {...baseQuery, 'page': '$page'}),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20));
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (response.statusCode != 200) {
          throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
        }
        final data = Map<String, dynamic>.from(decoded as Map);
        total = (data['totalCount'] as num?)?.toInt() ?? 0;
        if (total > 5000) throw Exception('عدد النتائج يتجاوز 5000؛ ضيّق نطاق التصفية ثم أعد التصدير.');
        all.addAll((data['items'] as List? ?? const [])
            .whereType<Map>().map((item) => Map<String, dynamic>.from(item)));
        if (all.length >= total || (data['items'] as List? ?? const []).isEmpty) break;
      }
      String csv(dynamic value) {
        final text = value?.toString() ?? '';
        return '"${text.replaceAll('"', '""')}"';
      }
      final rows = <String>[
        ['id', 'status', 'provider', 'learner_email', 'creator_profile_id',
          'currency', 'gross_amount_minor', 'refunded_amount_minor',
          'provider_transaction_id', 'created_at', 'updated_at'].map(csv).join(','),
        ...all.map((item) => [
          item['id'], item['status'], item['providerKey'], item['learnerEmail'],
          item['creatorProfileId'], item['currencyCode'], item['grossAmountMinor'],
          item['refundedAmountMinor'], item['providerTransactionId'],
          item['createdAt'], item['updatedAt'],
        ].map(csv).join(',')),
      ];
      await Clipboard.setData(ClipboardData(text: rows.join('\r\n')));
      if (mounted) setState(() => _error = null);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم نسخ ${all.length} معاملة بصيغة CSV إلى الحافظة.')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(dynamic amount, dynamic currency) =>
      '${(amount as num?)?.toInt() ?? 0} ${currency ?? ''}';

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سجل المعاملات المالية'),
        actions: [IconButton(onPressed: _busy ? null : () => _load(), icon: const Icon(Icons.refresh))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('سجل المعاملات المسجلة لدى المنصة. بيئة الدفع الحالية تجريبية ولا تعني أن بوابة دفع حقيقية مفعّلة.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _status,
            decoration: const InputDecoration(labelText: 'حالة المعاملة', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem<String>(value: null, child: Text('كل الحالات')),
              DropdownMenuItem(value: 'created', child: Text('منشأة')),
              DropdownMenuItem(value: 'pending', child: Text('قيد الانتظار')),
              DropdownMenuItem(value: 'authorized', child: Text('مصرح بها')),
              DropdownMenuItem(value: 'captured', child: Text('محصلة')),
              DropdownMenuItem(value: 'failed', child: Text('فاشلة')),
              DropdownMenuItem(value: 'cancelled', child: Text('ملغاة')),
              DropdownMenuItem(value: 'partially_refunded', child: Text('مستردة جزئياً')),
              DropdownMenuItem(value: 'refunded', child: Text('مستردة')),
            ],
            onChanged: _busy ? null : (value) => setState(() => _status = value),
          ),
          const SizedBox(height: 10),
          TextField(controller: _currency, textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'رمز العملة (اختياري مثل USD)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _createdFrom,
            decoration: const InputDecoration(labelText: 'من تاريخ ISO-8601 (شامل)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _createdTo,
            decoration: const InputDecoration(labelText: 'إلى تاريخ ISO-8601 (غير شامل)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: _busy ? null : () => _load(page: 1),
            icon: const Icon(Icons.filter_alt), label: const Text('تطبيق التصفية')),
          OutlinedButton.icon(onPressed: _busy ? null : _exportCsv,
            icon: const Icon(Icons.file_download_outlined), label: const Text('تصدير النتائج CSV')),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
          Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('عدد النتائج: $_totalCount • الصفحة $_page')),
          if (!_busy && _items.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد معاملات مطابقة.'))),
          for (final item in _items)
            Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_money(item['grossAmountMinor'], item['currencyCode']),
                  style: Theme.of(context).textTheme.titleMedium),
                Text('الحالة: ${item['status']} • المزود: ${item['providerKey']}'),
                if (item['learnerEmail'] != null) SelectableText('بريد المتعلم: ${item['learnerEmail']}'),
                if (item['creatorProfileId'] != null) SelectableText('معرّف مساحة المدرس: ${item['creatorProfileId']}'),
                Text('المبلغ المسترد: ${_money(item['refundedAmountMinor'], item['currencyCode'])}'),
                if (item['providerTransactionId'] != null) SelectableText('مرجع المزود: ${item['providerTransactionId']}'),
                SelectableText('معرّف المعاملة: ${item['id']}'),
                Text('تاريخ الإنشاء: ${item['createdAt']}'),
              ],
            ))),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            OutlinedButton.icon(onPressed: _busy || _page <= 1 ? null : () => _load(page: _page - 1),
              icon: const Icon(Icons.chevron_right), label: const Text('الأحدث')),
            Text('$_page / ${(_totalCount / _pageSize).ceil().clamp(1, 999999)}'),
            OutlinedButton.icon(onPressed: _busy || _page * _pageSize >= _totalCount ? null : () => _load(page: _page + 1),
              icon: const Icon(Icons.chevron_left), label: const Text('الأقدم')),
          ]),
        ],
      ),
    ),
  );
}

class AdminPayoutReviewPage extends StatefulWidget {
  const AdminPayoutReviewPage({super.key});

  @override
  State<AdminPayoutReviewPage> createState() => _AdminPayoutReviewPageState();
}

class _AdminPayoutReviewPageState extends State<AdminPayoutReviewPage> {
  final _providerReference = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerReference.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _items = (decoded as List)
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String id, String status) async {
    if (_busy) return;
    if (status == 'paid') {
      setState(() => _error = 'تأكيد الدفع غير متاح حتى ربط مزود تحويل فعلي والتحقق من نتيجة التحويل.');
      return;
    }
    final reference = _providerReference.text.trim();
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'status': status,
          'providerPayoutReference': reference.isEmpty ? null : reference,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم تحديث طلب السحب إلى الحالة: ${decoded['status'] ?? status}');
      await _loadAfterReview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterReview() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && mounted) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
        setState(() => _items = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // The mutation result is already confirmed; retain the current queue if refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات سحب المدرسين'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'يمكن مراجعة الطلبات والموافقة عليها أو رفضها وبدء معالجتها. تأكيد حالة «مدفوع» معطّل حالياً حتى يتوفر تكامل تحويل فعلي يتحقق من نتيجة المزود؛ إدخال مرجع يدوي لا يثبت وصول الأموال.',
          ),
          const SizedBox(height: 12),
          _field(_providerReference, 'مرجع متابعة اختياري لدى مزود التحويل'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
          if (_message != null)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
          if (!_busy && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد طلبات سحب مفتوحة حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['amountMinor']} ${item['currencyCode']} • ${item['status']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText('المدرس: ${item['creatorProfileId']}'),
                    SelectableText('المزود: ${item['payoutProvider']}'),
                    SelectableText('مرجع الوجهة: ${item['destinationReference']}'),
                    Text('تاريخ الطلب: ${item['createdAt']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'under_review'),
                          child: const Text('قيد المراجعة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'approved'),
                          child: const Text('موافقة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'rejected'),
                          child: const Text('رفض'),
                        ),
                        if (item['status'] == 'approved')
                          OutlinedButton(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'processing'),
                            child: const Text('بدء تنفيذ التحويل'),
                          ),
                        if (item['status'] == 'processing') ...[
                          OutlinedButton(
                            onPressed: _busy ? null : () => _review(item['id'].toString(), 'failed'),
                            child: const Text('تعذّر التحويل'),
                          ),
                          const Chip(
                            avatar: Icon(Icons.lock_outline, size: 16),
                            label: Text('تأكيد الدفع غير متاح قبل تكامل المزود'),
                          ),
                        ],
                        if (['requested', 'under_review', 'approved'].contains(item['status']))
                          OutlinedButton(
                            onPressed: _busy ? null : () => _review(item['id'].toString(), 'cancelled'),
                            child: const Text('إلغاء الطلب'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}

class AdminAuditLogPage extends StatefulWidget {
  const AdminAuditLogPage({super.key});

  @override
  State<AdminAuditLogPage> createState() => _AdminAuditLogPageState();
}

class _AdminAuditLogPageState extends State<AdminAuditLogPage> {
  final _academyId = TextEditingController();
  final _action = TextEditingController();
  final _resourceType = TextEditingController();
  final _actorEmail = TextEditingController();
  final _createdFrom = TextEditingController();
  final _createdTo = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  int _page = 1;
  int _pageSize = 50;
  int _totalCount = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _academyId.dispose();
    _action.dispose();
    _resourceType.dispose();
    _actorEmail.dispose();
    _createdFrom.dispose();
    _createdTo.dispose();
    super.dispose();
  }

  Future<void> _exportCsv() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final query = <String, String>{};
      final academyId = _academyId.text.trim();
      final action = _action.text.trim();
      final resourceType = _resourceType.text.trim();
      final actorEmail = _actorEmail.text.trim();
      final createdFrom = _createdFrom.text.trim();
      final createdTo = _createdTo.text.trim();
      if (academyId.isNotEmpty) query['academyId'] = academyId;
      if (action.isNotEmpty) query['action'] = action;
      if (resourceType.isNotEmpty) query['resourceType'] = resourceType;
      if (actorEmail.isNotEmpty) query['actorEmail'] = actorEmail;
      if (createdFrom.isNotEmpty) query['createdFrom'] = createdFrom;
      if (createdTo.isNotEmpty) query['createdTo'] = createdTo;
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/audit-events/export')
          .replace(queryParameters: query);
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        String message = 'HTTP ${response.statusCode}';
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map) {
            message = decoded['detail']?.toString() ??
                decoded['title']?.toString() ??
                decoded['code']?.toString() ??
                message;
          }
        } catch (_) {}
        throw Exception(message);
      }
      final csv = utf8.decode(response.bodyBytes, allowMalformed: true)
          .replaceFirst('\uFEFF', '');
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم نسخ ملف CSV إلى الحافظة')),
        );
      }
    } catch (error) {
      if (mounted) setState(() =>
          _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load({bool resetPage = false}) async {
    if (_busy) return;
    if (resetPage) _page = 1;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final query = <String, String>{
        'page': _page.toString(),
        'pageSize': _pageSize.toString(),
      };
      final academyId = _academyId.text.trim();
      final action = _action.text.trim();
      if (academyId.isNotEmpty) query['academyId'] = academyId;
      if (action.isNotEmpty) query['action'] = action;
      final resourceType = _resourceType.text.trim();
      if (resourceType.isNotEmpty) query['resourceType'] = resourceType;
      final actorEmail = _actorEmail.text.trim();
      if (actorEmail.isNotEmpty) query['actorEmail'] = actorEmail;
      final createdFrom = _createdFrom.text.trim();
      final createdTo = _createdTo.text.trim();
      if (createdFrom.isNotEmpty) query['createdFrom'] = createdFrom;
      if (createdTo.isNotEmpty) query['createdTo'] = createdTo;
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/audit-events')
          .replace(queryParameters: query);
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (decoded is! Map) throw const FormatException('صيغة سجل التدقيق غير صحيحة');
      final items = (decoded['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) setState(() {
        _items = items;
        _totalCount = (decoded['totalCount'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() =>
          _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _metadataText(dynamic raw) {
    if (raw is! String || raw.isEmpty) return '{}';
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سجل التدقيق الإداري'),
        actions: [
          IconButton(
            tooltip: 'تحديث السجل',
            onPressed: _busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'يعرض هذا السجل العمليات الإدارية المسجلة في المنصة. اترك معرّف الأكاديمية فارغاً لعرض السجل العام عند الدخول بصلاحية المدير العام.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _academyId,
            decoration: const InputDecoration(
              labelText: 'معرّف الأكاديمية (اختياري للمدير العام)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _action,
            decoration: const InputDecoration(
              labelText: 'تصفية حسب نوع العملية (اختياري)',
              hintText: 'مثال: course.updated',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _resourceType,
            decoration: const InputDecoration(
              labelText: 'نوع المورد (اختياري)',
              hintText: 'مثال: course أو lesson أو membership',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _actorEmail,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني لمنفذ العملية (اختياري)',
              hintText: 'admin@example.com',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _createdFrom,
            decoration: const InputDecoration(
              labelText: 'من تاريخ ووقت (ISO 8601 اختياري)',
              hintText: '2026-12-01T00:00:00Z',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _createdTo,
            decoration: const InputDecoration(
              labelText: 'إلى تاريخ ووقت (ISO 8601 اختياري، غير شامل)',
              hintText: '2026-12-07T00:00:00Z',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : () => _load(resetPage: true),
            icon: const Icon(Icons.filter_alt_outlined),
            label: const Text('تطبيق التصفية'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _exportCsv,
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('تصدير النتائج إلى CSV ونسخها'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          const SizedBox(height: 8),
          Text('عدد الأحداث المطابقة: $_totalCount'),
          if (!_busy && _items.isEmpty && _error == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد أحداث ضمن هذا النطاق.')),
            ),
          for (final item in _items)
            Card(
              child: ExpansionTile(
                leading: const Icon(Icons.history),
                title: Text(item['action']?.toString() ?? 'عملية إدارية'),
                subtitle: Text(
                  '${item['createdAt'] ?? ''} • ${item['actorEmail'] ?? item['actorUserId'] ?? 'منفذ غير معروف'}',
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: SelectableText(
                      'الأكاديمية: ${item['academyId'] ?? 'عام'}\n'
                      'نوع المورد: ${item['resourceType'] ?? '-'}\n'
                      'معرّف المورد: ${item['resourceId'] ?? '-'}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: SelectableText('البيانات الوصفية:\n${_metadataText(item['metadataJson'])}'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _busy || _page <= 1
                    ? null
                    : () { setState(() => _page--); _load(); },
                icon: const Icon(Icons.chevron_right),
                label: const Text('الأحدث'),
              ),
              const SizedBox(width: 12),
              Text('صفحة $_page'),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _busy || _page * _pageSize >= _totalCount
                    ? null
                    : () { setState(() => _page++); _load(); },
                icon: const Icon(Icons.chevron_left),
                label: const Text('الأقدم'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _academyId = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _userEmail = TextEditingController();
  final _userPassword = TextEditingController();
  final _userAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _commissionCreatorId = TextEditingController();
  final _commissionCountry = TextEditingController();
  final _commissionBasisPoints = TextEditingController(text: '1500');
  final _providerCountry = TextEditingController();
  final _providerCurrency = TextEditingController(text: 'USD');
  final _billingPlanKey = TextEditingController();
  final _billingPlanNameAr = TextEditingController();
  final _billingPlanNameEn = TextEditingController();
  final _billingPlanId = TextEditingController();
  final _billingPriceCountry = TextEditingController();
  final _billingPriceCurrency = TextEditingController(text: 'USD');
  final _billingPriceAmountMinor = TextEditingController();
  final _billingPriceReason = TextEditingController();
  String _billingInterval = 'monthly';
  String _billingPriceProvider = 'web';
  String _commissionProductType = 'course';
  String _sandboxProviderStatus = 'disabled';
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _membershipRole = 'student';
  int _courseVersion = 1;
  bool _busy = false;
  String? _message;
  late Future<Catalogue> _adminCatalogue;

  @override
  void initState() {
    super.initState();
    _adminCatalogue = _loadAdminCatalogue();
  }

  Future<Catalogue> _loadAdminCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الإدارة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return Catalogue.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  @override
  void dispose() {
    for (final controller in [
      _academyId, _academyAr, _academyEn, _userEmail, _userPassword,
      _userAcademy, _courseId, _courseTitleAr, _courseTitleEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _commissionCreatorId, _commissionCountry, _commissionBasisPoints,
      _providerCountry, _providerCurrency,
      _billingPlanKey, _billingPlanNameAr, _billingPlanNameEn, _billingPlanId,
      _billingPriceCountry, _billingPriceCurrency, _billingPriceAmountMinor, _billingPriceReason,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBillingPlan() => _run(() async {
    final key = _billingPlanKey.text.trim().toLowerCase();
    final nameAr = _billingPlanNameAr.text.trim();
    final nameEn = _billingPlanNameEn.text.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(key)) {
      throw Exception('مفتاح الخطة يجب أن يكون من 2 إلى 64 حرفاً لاتينياً أو رقماً أو - أو _.');
    }
    if (nameAr.length < 2 || nameEn.length < 2) {
      throw Exception('أدخل اسم الخطة بالعربية والإنجليزية.');
    }
    final result = await _post('/api/v1/admin/billing/plans', {
      'planKey': key,
      'displayName': {'ar': nameAr, 'en': nameEn},
      'billingInterval': _billingInterval,
    });
    _billingPlanId.text = result['id']?.toString() ?? '';
    if (mounted) setState(() => _message =
        'تم إنشاء الخطة. معرّفها: ${_billingPlanId.text}. استخدمه لتحديد أسعار البلدان والعملات.');
  });

  Future<void> _saveBillingPrice() => _run(() async {
    final planId = _billingPlanId.text.trim();
    final country = _billingPriceCountry.text.trim().toUpperCase();
    final currency = _billingPriceCurrency.text.trim().toUpperCase();
    final amount = int.tryParse(_billingPriceAmountMinor.text.trim());
    final reason = _billingPriceReason.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(planId)) throw Exception('أدخل معرّف خطة UUID صحيحاً.');
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
    }
    if (amount == null || amount < 0) throw Exception('أدخل السعر بأصغر وحدة للعملة.');
    if (reason.length < 3 || reason.length > 500) {
      throw Exception('اكتب سبب تغيير السعر (3 إلى 500 محرف).');
    }
    await _post('/api/v1/admin/billing/plans/$planId/prices', {
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'amountMinor': amount,
      'provider': _billingPriceProvider,
      'providerProductId': null,
      'reason': reason,
    });
    if (mounted) setState(() => _message =
        'تم حفظ السعر: $amount بوحدات العملة الصغرى من $currency' +
        (country.isEmpty ? ' (افتراضي).' : ' — $country.'));
  });

  Future<void> _saveCommissionRule() => _run(() async {
    final rawCreatorId = _commissionCreatorId.text.trim();
    final creatorId = rawCreatorId.isEmpty ? null : rawCreatorId;
    if (creatorId != null && !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(creatorId)) {
      throw Exception('معرّف المدرس يجب أن يكون UUID صحيحاً أو يترك فارغاً كقاعدة عامة.');
    }
    final basisPoints = int.tryParse(_commissionBasisPoints.text.trim());
    if (basisPoints == null || basisPoints < 0 || basisPoints > 10000) {
      throw Exception('أدخل نسبة عمولة بين 0 و10000 نقطة أساس.');
    }
    await _post('/api/v1/admin/billing/commission-rules', {
      'creatorProfileId': creatorId,
      'countryCode': _commissionCountry.text.trim().isEmpty
          ? null : _commissionCountry.text.trim().toUpperCase(),
      'productType': _commissionProductType,
      'commissionBasisPoints': basisPoints,
    });
    if (mounted) setState(() => _message =
        'تم حفظ قاعدة العمولة: ${(basisPoints / 100).toStringAsFixed(2)}%');
  });

  Future<void> _saveSandboxProvider() => _run(() async {
    final country = _providerCountry.text.trim().toUpperCase();
    final currency = _providerCurrency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف مثل USD أو TRY.');
    }
    final result = await _post('/api/v1/admin/billing/providers', {
      'providerKey': 'sandbox',
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'environment': 'sandbox',
      'status': _sandboxProviderStatus,
      'credentialsSecretReference': null,
      'capabilities': {
        'checkout': true,
        'refunds': true,
        'payouts': false,
        'mode': 'simulated_only',
      },
    });
    if (mounted) setState(() => _message =
        'تم حفظ إعداد sandbox للبلد ${country.isEmpty ? 'الافتراضي' : country} والعملة $currency. لا توجد حركة أموال حقيقية. الحالة: ${result['status']}');
  });

  Future<void> _createAcademy() => _run(() async {
    final result = await _post('/api/v1/admin/academies', {
      'id': _academyId.text.trim(),
      'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
      'stage': _stage,
      'registrationMode': _registrationMode,
    });
    if (mounted) setState(() {
      _message = 'تم إنشاء الأكاديمية ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createUser() => _run(() async {
    final result = await _post('/api/v1/admin/users', {
      'email': _userEmail.text.trim(),
      'password': _userPassword.text,
      'academyId': _userAcademy.text.trim(),
      'role': _membershipRole,
      'status': 'active',
    });
    if (mounted) setState(() => _message = 'تم إنشاء الحساب ${result['email']} بدور ${result['academyRole']}');
  });

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim();
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': '', 'en': ''},
      'academic': {
        'stage': _stage,
        'gradeOrYear': null,
        'subjectId': id,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    });
    _courseVersion = result['contentVersion'] as int? ?? 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء الدورة ${result['id']} كمسودة خاصة';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createLevel() => _run(() async {
    final levelId = _levelId.text.trim();
    final result = await _post(
      '/api/v1/admin/academies/${_academyId.text.trim()}/courses/${_courseId.text.trim()}/levels',
      {
        'expectedCourseVersion': _courseVersion,
        'level': {
          'schemaVersion': '1.0.0',
          'documentType': 'level',
          'id': levelId,
          'courseId': _courseId.text.trim(),
          'title': {'ar': _levelTitleAr.text.trim(), 'en': _levelTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'units': [
            {
              'id': '${levelId}-unit-01',
              'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
              'order': 1000,
              'lessons': [],
            }
          ],
          'assessments': [],
          'liveSessions': [],
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        },
      },
    );
    _courseVersion += 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء المستوى ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Widget _field(TextEditingController controller, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إدارة الأكاديميات والمناهج')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _section('خطط اشتراك المنصة وأسعارها', [
                const Text(
                  'المدير العام وحده يستطيع إنشاء الخطط وتحديد أسعارها. تحفظ الأسعار بحسب البلد والعملة ومزود المتجر. استخدم أصغر وحدة للعملة (مثلاً 1000 = 10.00 في العملات ذات منزلتين عشريتين).',
                ),
                _field(_billingPlanKey, 'مفتاح الخطة (مثل learner_monthly)'),
                _field(_billingPlanNameAr, 'اسم الخطة بالعربية'),
                _field(_billingPlanNameEn, 'اسم الخطة بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _billingInterval,
                  decoration: const InputDecoration(labelText: 'دورية الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('شهري')),
                    DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
                    DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingInterval = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createBillingPlan,
                  icon: const Icon(Icons.add_card),
                  label: const Text('إنشاء خطة اشتراك'),
                ),
                _field(_billingPlanId, 'معرّف الخطة UUID (يُملأ بعد الإنشاء)'),
                _field(_billingPriceCountry, 'رمز البلد (اختياري — اتركه عاماً إن لزم)'),
                _field(_billingPriceCurrency, 'رمز العملة (3 أحرف)'),
                _field(_billingPriceAmountMinor, 'السعر بأصغر وحدة للعملة', keyboard: TextInputType.number),
                _field(_billingPriceReason, 'سبب إنشاء السعر أو تغييره'),
                DropdownButtonFormField<String>(
                  value: _billingPriceProvider,
                  decoration: const InputDecoration(labelText: 'قناة الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'web', child: Text('الويب')),
                    DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
                    DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
                    DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingPriceProvider = value ?? 'web'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveBillingPrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر الخطة'),
                ),
              ]),
              _section('إعدادات مزودي الدفع حسب الدولة', [
                const Text('استعرض مزودي الدفع وإعداداتهم حسب الدولة والعملة والبيئة والحالة. لا تعرض هذه الشاشة أي أسرار أو بيانات اعتماد حساسة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPaymentProvidersPage(),
                  )),
                  icon: const Icon(Icons.account_balance_outlined),
                  label: const Text('فتح دليل مزودي الدفع'),
                ),
              ]),
              _section('مطابقة دفتر المدفوعات', [
                const Text('اكتشف حالات عدم الاتساق بين معاملات الدفع وعمولات المدرسين ومراجع مزودي الدفع والاستردادات.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminBillingReconciliationPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('فتح تقرير المطابقة'),
                ),
              ]),
              _section('المعاملات المالية', [
                const Text('استعرض سجل معاملات السوق مع تصفية حسب حالة الدفع والعملة ومراجعة مراجع المزود والمبالغ المستردة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPaymentTransactionsPage(),
                  )),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('فتح سجل المعاملات المالية'),
                ),
              ]),
              _section('طلبات سحب المدرسين', [
                const Text('راجع طلبات السحب وحدث حالتها. لا تؤكد الدفع إلا بعد تنفيذ التحويل خارج المنصة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPayoutReviewPage(),
                  )),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('مراجعة طلبات السحب'),
                ),
              ]),
              _section('سجل التدقيق الإداري', [
                const Text('تتبّع عمليات الإدارة مع تصفية حسب الأكاديمية ونوع العملية، مع إظهار هوية المنفذ والبيانات المرتبطة بالحدث.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminAuditLogPage(),
                  )),
                  icon: const Icon(Icons.history),
                  label: const Text('فتح سجل التدقيق'),
                ),
              ]),
              _section('السوق التعليمي: العمولات ومزود الدفع التجريبي', [
                const Text(
                  'اضبط عمولة المنصة حسب نوع المنتج والبلد أو المدرس. اترك البلد ومعرّف المدرس فارغين لتكوين قاعدة عامة. النسبة بالنقاط الأساسية: 1500 = 15%.',
                ),
                _field(_commissionCreatorId, 'معرّف مساحة المدرس (اختياري — UUID)'),
                _field(_commissionCountry, 'رمز الدولة (اختياري — حرفان مثل SY أو TR)'),
                DropdownButtonFormField<String>(
                  value: _commissionProductType,
                  decoration: const InputDecoration(labelText: 'نوع المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'course', child: Text('دورة')),
                    DropdownMenuItem(value: 'subscription', child: Text('اشتراك')),
                    DropdownMenuItem(value: 'live_session', child: Text('جلسة مباشرة')),
                    DropdownMenuItem(value: 'digital_resource', child: Text('مورد رقمي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _commissionProductType = value ?? 'course'),
                ),
                const SizedBox(height: 12),
                _field(_commissionBasisPoints, 'العمولة بالنقاط الأساسية (0 إلى 10000)'),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveCommissionRule,
                  icon: const Icon(Icons.percent),
                  label: const Text('حفظ قاعدة العمولة'),
                ),
                const Divider(height: 28),
                const Text(
                  'تهيئة الدفع التجريبي فقط. هذا لا يفعّل أي مزود دفع حقيقي ولا ينفّذ تحويلات مالية.',
                ),
                _field(_providerCountry, 'رمز الدولة (اختياري)'),
                _field(_providerCurrency, 'رمز العملة (3 أحرف)'),
                DropdownButtonFormField<String>(
                  value: _sandboxProviderStatus,
                  decoration: const InputDecoration(labelText: 'حالة sandbox'),
                  items: const [
                    DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                    DropdownMenuItem(value: 'active', child: Text('مفعّل للاختبار المحاكى')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _sandboxProviderStatus = value ?? 'disabled'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveSandboxProvider,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('حفظ إعداد الدفع التجريبي'),
                ),
              ]),
              _section('اعتماد ملفات المدرّسين المستقلين', [
                const Text('راجع الملفات التعريفية للمدرّسين المستقلين واعتمدها قبل ظهورها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const EducatorProfileReviewPage(),
                  )),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('مراجعة ملفات المدرّسين'),
                ),
              ]),
              _section('طلبات المدرسين وصناع المحتوى', [
                const Text('راجع طلبات إنشاء مساحات المدرسين المستقلين وقنوات المحتوى قبل تفعيلها.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorWorkspaceReviewPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('مراجعة طلبات مساحات المدرسين'),
                ),
              ]),
              _section('مراجعة الدورات والقوائم المستقلة', [
                const Text('راجع الدورات وقوائم YouTube التي أرسلها المدرسون وصناع المحتوى قبل نشرها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorContentReviewPage(),
                  )),
                  icon: const Icon(Icons.rate_review_outlined),
                  label: const Text('مراجعة الدورات والقوائم التعليمية'),
                ),
              ]),
              _section('المحتوى الحالي وإدارته', [
                FutureBuilder<Catalogue>(
                  future: _adminCatalogue,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Text('تعذر تحميل المحتوى: ${snapshot.error}');
                    }
                    final catalogue = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${catalogue.academies.length} أكاديمية • ${catalogue.courses.length} دورة'),
                        const SizedBox(height: 8),
                        for (final course in catalogue.courses)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                            subtitle: Text('${course['academyId']} • ${course['status']} • ${course['reviewStatus']}'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(
                                academyId: course['academyId'].toString(),
                                courseId: course['id'].toString(),
                              ),
                            )),
                          ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _adminCatalogue = _loadAdminCatalogue()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث الفهرس'),
                ),
              ]),
              _section('1. إنشاء أكاديمية', [
                _field(_academyId, 'معرّف الأكاديمية (مثال: languages)'),
                _field(_academyAr, 'اسم الأكاديمية بالعربية'),
                _field(_academyEn, 'اسم الأكاديمية بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _stage,
                  decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                  items: const [
                    DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                    DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                    DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                    DropdownMenuItem(value: 'professional', child: Text('الدورات المهنية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _registrationMode,
                  decoration: const InputDecoration(labelText: 'سياسة التسجيل'),
                  items: const [
                    DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                    DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                    DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _registrationMode = value ?? 'approval'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createAcademy, child: const Text('إنشاء الأكاديمية')),
              ]),
              _section('2. إنشاء حساب وإسناده إلى أكاديمية', [
                _field(_userEmail, 'البريد الإلكتروني'),
                _field(_userPassword, 'كلمة مرور مؤقتة (12 محرفاً على الأقل)', secret: true),
                _field(_userAcademy, 'معرّف الأكاديمية'),
                DropdownButtonFormField<String>(
                  value: _membershipRole,
                  decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                    DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _membershipRole = value ?? _membershipRole),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createUser, child: const Text('إنشاء الحساب')),
              ]),
              _section('3. إنشاء دورة', [
                _field(_courseId, 'معرّف الدورة'),
                _field(_courseTitleAr, 'اسم الدورة بالعربية'),
                _field(_courseTitleEn, 'اسم الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                Text('إصدار الدورة المتوقع: $_courseVersion'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createLevel, child: const Text('إنشاء المستوى')),
              ]),
              if (_busy) const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              if (_message != null)
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_message!),
                )),
            ],
          ),
        ),
      );
}



class _LearningMetric extends StatelessWidget {
  const _LearningMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      );
}

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({super.key});

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  Map<String, String> _courseTitles = {};
  String? _certificateRequestingFor;
  late Future<List<Map<String, dynamic>>> _certificates;
  bool _recommendationsLoading = false;
  bool _recommendationsLoaded = false;
  List<Map<String, dynamic>> _recommendations = [];
  String? _recommendationError;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل شهاداتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الشهادات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدورات غير صحيحة');
    final enrollments = decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        titles[key] = _localizedText(course['title']) ?? course['id'].toString();
      }
      if (mounted) setState(() => _courseTitles = titles);
    } catch (_) {
      // Progress remains available even if the public catalogue is temporarily offline.
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    final refreshed = _loadEnrollments();
    final refreshedCertificates = _loadCertificates();
    setState(() {
      _enrollments = refreshed;
      _certificates = refreshedCertificates;
    });
    await Future.wait([refreshed, refreshedCertificates]);
  }

  Future<void> _openCertificate(Map<String, dynamic> certificate) async {
    final number = certificate['certificateNumber']?.toString();
    if (number == null || number.isEmpty || certificate['status'] != 'issued') return;

    final uri = buildCertificatePageUri(
      apiUrl: apiBaseUrl,
      certificateNumber: number,
      pageUrl: certificatePageBaseUrl,
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من نشر certificate.html بجانب واجهة المنصة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من إعدادات المتصفح.')),
        );
      }
    }
  }

  Future<void> _requestCertificate(Map<String, dynamic> enrollment) async {
    final enrollmentId = enrollment['enrollmentId']?.toString();
    final academyId = enrollment['academyId']?.toString();
    final courseId = enrollment['courseId']?.toString();
    if (enrollmentId == null || academyId == null || courseId == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    setState(() => _certificateRequestingFor = enrollmentId);
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/certificate',
      ).replace(queryParameters: {'academyId': academyId, 'courseId': courseId});
      final response = await http.post(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'course_not_completed' => 'أكمل جميع الدروس المنشورة في الدورة أولاً.',
          'course_has_no_published_lessons' => 'لا توجد دروس منشورة مؤهلة لإصدار شهادة.',
          'course_has_no_published_levels' => 'لا توجد مستويات منشورة في هذه الدورة.',
          'published_level_unavailable' => 'تعذر التحقق من أحد مستويات الدورة المنشورة.',
          'certificate_revoked' => 'هذه الشهادة ملغاة. يرجى التواصل مع إدارة الأكاديمية.',
          _ => 'تعذر إصدار الشهادة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final certificate = Map<String, dynamic>.from(decoded);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.workspace_premium_outlined, size: 42),
          title: const Text('شهادة إتمام الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تم التحقق من إكمال جميع الدروس المنشورة.'),
              const SizedBox(height: 12),
              const Text('رقم الشهادة'),
              SelectableText(
                certificate['certificateNumber']?.toString() ?? '-',
                style: Theme.of(dialogContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('تاريخ الإصدار: ${_formatLearningActivity(certificate['issuedAt'].toString())}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (mounted) {
        try {
          await _refresh();
        } catch (_) {
          // Certificate issuance succeeded; a dashboard refresh can be retried separately.
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _certificateRequestingFor = null);
    }
  }

  Future<void> _requestCourseRecommendations() async {
    final goalController = TextEditingController();
    final interestsController = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتشف دورات تناسب هدفك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalController,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'ما الذي تريد تعلمه؟',
                hintText: 'مثال: تعلم تطوير تطبيقات الهاتف',
                helperText: 'لا تكتب اسمك أو بريدك أو أي معلومات شخصية.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: interestsController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'اهتمامات إضافية (اختياري)',
                hintText: 'برمجة، تصميم، قواعد بيانات',
              helperText: 'اكتب موضوعات تعليمية فقط، دون بيانات شخصية.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final goal = goalController.text.trim();
              if (goal.length >= 2) {
                Navigator.of(dialogContext).pop({
                  'goal': goal,
                  'interests': interestsController.text.trim(),
                });
              }
            },
            child: const Text('ابحث عن دورات'),
          ),
        ],
      ),
    );
    goalController.dispose();
    interestsController.dispose();
    if (request == null || !mounted) return;

    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    final interests = (request['interests'] ?? '')
        .split(RegExp(r'[,،;；]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value.length <= 100)
        .take(20)
        .toList();

    setState(() {
      _recommendationsLoading = true;
      _recommendationError = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/recommendations/courses'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({
          'goal': request['goal'],
          'interests': interests,
          'learnerLevel': 'unknown',
          'locale': 'ar',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        final message = switch (response.statusCode) {
          429 => 'وصلت إلى حد طلبات الاقتراح. حاول بعد دقيقة.',
          503 => 'خدمة الاقتراحات غير مفعّلة حالياً.',
          _ => 'تعذر الحصول على الاقتراحات (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['recommendations'] is! List) {
        throw const FormatException('صيغة اقتراحات الدورات غير صحيحة');
      }
      final recommendations = (decoded['recommendations'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _recommendations = recommendations;
          _recommendationsLoaded = true;
          _recommendationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recommendations = [];
          _recommendationsLoaded = false;
          _recommendationError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _recommendationsLoading = false);
    }
  }

  String _enrollmentStatusLabel(String? status) => switch (status) {
    'active' => 'نشطة',
    'completed' => 'مكتملة',
    'pending' => 'بانتظار الموافقة',
    'cancelled' => 'ملغاة',
    'expired' => 'منتهية',
    _ => status ?? 'غير محددة',
  };

  String _formatLearningActivity(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    final date = '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعلمي ودوراتي'),
            actions: [
              IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _enrollments,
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
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(snapshot.error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final items = [...(snapshot.data ?? const <Map<String, dynamic>>[])];
              items.sort((a, b) {
                final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(aDate ?? DateTime.fromMillisecondsSinceEpoch(0));
              });
              final completedCourses = items.where((item) => item['status'] == 'completed').length;
              final totalTracked = items.fold<int>(0, (sum, item) =>
                  sum + ((item['trackedLessons'] as num?)?.toInt() ?? 0));
              final totalCompleted = items.fold<int>(0, (sum, item) =>
                  sum + ((item['completedLessons'] as num?)?.toInt() ?? 0));
              final overallProgress = calculateWeightedLearningProgress(items);
              return RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length + (items.isEmpty ? 4 : 3),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ملخص رحلتك التعليمية',
                                  style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 20,
                                runSpacing: 12,
                                children: [
                                  _LearningMetric(label: 'الدورات', value: '${items.length}', icon: Icons.menu_book_outlined),
                                  _LearningMetric(label: 'دورات مكتملة', value: '${completedCourses}', icon: Icons.verified_outlined),
                                  _LearningMetric(label: 'الدروس المكتملة', value: '${totalCompleted} / ${totalTracked}', icon: Icons.task_alt_outlined),
                                  _LearningMetric(label: 'متوسط التقدم', value: '${overallProgress.toStringAsFixed(0)}%', icon: Icons.trending_up),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return FutureBuilder<List<Map<String, dynamic>>>(
                        future: _certificates,
                        builder: (context, certificateSnapshot) {
                          if (certificateSnapshot.hasError) {
                            return Card(child: ListTile(
                              leading: const Icon(Icons.workspace_premium_outlined),
                              title: const Text('شهاداتي'),
                              subtitle: Text(certificateSnapshot.error.toString()),
                              trailing: IconButton(
                                tooltip: 'إعادة تحميل الشهادات',
                                onPressed: () => setState(() => _certificates = _loadCertificates()),
                                icon: const Icon(Icons.refresh),
                              ),
                            ));
                          }
                          final certificates = certificateSnapshot.data ?? const [];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  if (certificateSnapshot.connectionState == ConnectionState.waiting)
                                    const LinearProgressIndicator()
                                  else if (certificates.isEmpty)
                                    const Text('ستظهر هنا شهادات الدورات التي أكملتها وأُصدرت لك.')
                                  else
                                    ...certificates.map((certificate) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(certificate['status'] == 'issued'
                                          ? Icons.verified_outlined : Icons.gpp_bad_outlined),
                                      title: SelectableText(certificate['certificateNumber']?.toString() ?? '-'),
                                      subtitle: Text('الدورة: ${_courseTitles['${certificate['academyId']}:${certificate['courseId']}'] ?? certificate['courseId']} • ${_formatLearningActivity(certificate['issuedAt']?.toString() ?? '')}'),
                                      trailing: certificate['status'] == 'issued'
                                          ? IconButton(
                                              tooltip: 'عرض الشهادة وطباعتها',
                                              onPressed: () => _openCertificate(certificate),
                                              icon: const Icon(Icons.open_in_new),
                                            )
                                          : const Text('ملغاة'),
                                    )),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    }
                    if (index == 2) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'اقتراحات تناسب أهدافك',
                                      style: Theme.of(context).textTheme.titleLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'طلب اقتراحات جديدة',
                                    onPressed: _recommendationsLoading
                                        ? null
                                        : _requestCourseRecommendations,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('اكتب هدفك التعليمي لنرتب لك الدورات المنشورة والمعتمدة الأقرب إليه.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _recommendationsLoading
                                    ? null
                                    : _requestCourseRecommendations,
                                icon: _recommendationsLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lightbulb_outline),
                                label: Text(_recommendationsLoading
                                    ? 'جارٍ البحث...'
                                    : 'اقترح لي دورات'),
                              ),
                              if (_recommendationError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _recommendationError!,
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                ),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const Divider(height: 24),
                                ..._recommendations.map((recommendation) {
                                  final academyId = recommendation['academyId']?.toString() ?? '';
                                  final courseId = recommendation['courseId']?.toString() ?? '';
                                  final title = _courseTitles['$academyId:$courseId'] ?? courseId;
                                  final score = (recommendation['score'] as num?)?.toInt() ?? 0;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                    title: Text(title),
                                    subtitle: Text(recommendation['rationale']?.toString() ?? ''),
                                    trailing: Text('$score%'),
                                    onTap: academyId.isEmpty || courseId.isEmpty
                                        ? null
                                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                              builder: (_) => CourseDetailPage(
                                                academyId: academyId,
                                                courseId: courseId,
                                              ),
                                            )),
                                  );
                                }),
                              ] else if (!_recommendationsLoading && _recommendationError == null) ...[
                                const SizedBox(height: 8),
                                Text(_recommendationsLoaded
                                    ? 'لا توجد دورات عامة منشورة ومعتمدة مناسبة في الفهرس حالياً.'
                                    : 'ستظهر الاقتراحات هنا بعد طلبها.'),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return const Card(child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لم تسجل في أي دورة بعد. تصفح الأكاديميات لاختيار دورتك الأولى.'),
                      ));
                    }
                    final item = items[index - 3];
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final completed = item['completedLessons'] ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _courseTitles['${item['academyId']}:${item['courseId']}']
                                  ?? item['courseId']?.toString()
                                  ?? 'دورة تعليمية',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('الأكاديمية: ${item['academyId'] ?? '-'}'),
                            Text('الحالة: ${_enrollmentStatusLabel(item['status']?.toString())}'),
                            if (item['lastActivityAt'] != null)
                              Text(
                                'آخر نشاط: ${_formatLearningActivity(item['lastActivityAt'].toString())}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0.0, 1.0),
                                      minHeight: 9,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text('${progress.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('الدروس المكتملة: $completed من $tracked درساً تم تتبعه'),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: canContinueEnrollment(item)
                                  ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                                        builder: (_) => CourseDetailPage(
                                          academyId: item['academyId'].toString(),
                                          courseId: item['courseId'].toString(),
                                        ),
                                      ))
                                  : null,
                              icon: const Icon(Icons.play_arrow),
                              label: Text(canContinueEnrollment(item)
                                  ? 'متابعة التعلم'
                                  : 'التعلم غير متاح لهذه الحالة'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: !canRequestEnrollmentCertificate(item)
                                  || _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? null
                                  : () => _requestCertificate(item),
                              icon: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.workspace_premium_outlined),
                              label: const Text('طلب شهادة الإتمام'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
}
),'');
    final courseId=id.isEmpty?'course_'+DateTime.now().microsecondsSinceEpoch.toString():id;
    final document={
      'schemaVersion':'1.0.0','documentType':'course','id':courseId,
      'slug':courseId.replaceAll('_','-'),
      'title':{'ar':title,'en':title},
      'description':{'ar':_courseDescription.text.trim(),'en':_courseDescription.text.trim()},
      'academic':{'stage':'professional','gradeOrYear':null,'subjectId':courseId,
        'specialtyId':null,'qualificationLevel':null,'jurisdiction':null},
      'delivery':{'mode':'self_paced','liveProvider':null},
      'status':'draft','visibility':'private','language':'ar',
      'supportedLanguages':['ar','en'],'levelRefs':[],'assessments':[],
      'instructorIds':[],'mediaPolicy':{'streamingOnly':true,'allowDownload':false,'watermark':true},
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
      'contentVersion':1,
    };
    await _request('POST','/api/v1/creator/courses',body:{'courseDocument':document},accepted:{201});
    _courseTitle.clear();_courseDescription.clear();
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _loadLevels(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/levels');
    if(mounted)setState(()=>_levels=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _createLevel()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_levelTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId='level_'+DateTime.now().microsecondsSinceEpoch.toString();
    final document={
      'schemaVersion':'1.0.0','documentType':'level','id':levelId,'courseId':courseId,
      'title':{'ar':title,'en':title},
      'description':{'ar':'','en':''},
      'units':[{'id':'unit_01','title':{'ar':'الوحدة الأولى','en':'Unit 1'},'order':0,'lessons':[]}],
      'assessments':[],'liveSessions':[],
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
    };
    await _request('POST','/api/v1/creator/courses/$courseId/levels',body:{'levelDocument':document},accepted:{201});
    _levelTitle.clear();await _loadLevels(courseId);
  });
  Future<void> _createLesson()=>_perform(() async {
    final courseId=_selectedCourseId, levelId=_selectedLevelId;
    if(courseId==null||levelId==null)throw Exception('اختر دورة ومستوى أولاً.');
    final selected=_levels.firstWhere((level)=>level['id'].toString()==levelId);
    final expectedVersion=(selected['version'] as num?)?.toInt()??1;
    final document=Map<String,dynamic>.from(jsonDecode(jsonEncode(selected)) as Map);
    final units=(document['units'] as List? ?? []);
    if(units.isEmpty)throw Exception('أضف وحدة إلى المستوى أولاً.');
    final unit=Map<String,dynamic>.from(units.first as Map);
    final lessons=(unit['lessons'] as List? ?? []).toList();
    final title=_lessonTitle.text.trim(), body=_lessonBody.text.trim();
    if(title.length<2||body.isEmpty)throw Exception('أدخل عنوان الدرس ومحتواه.');
    lessons.add({
      'id':'lesson_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'order':lessons.length*1000,
      'status':'draft','contentVersion':1,
      'content':{'blocks':[{'type':'text','text':{'ar':body,'en':body}}]},
    });
    unit['lessons']=lessons;
    units[0]=unit;
    document['units']=units;
    await _request('PUT','/api/v1/creator/courses/$courseId/levels/$levelId',
      body:{'expectedVersion':expectedVersion,'levelDocument':document},accepted:{200});
    _lessonTitle.clear();_lessonBody.clear();await _loadLevels(courseId);
  });
  Future<void> _submitCourse(Map<String,dynamic> course)=>_perform(() async {
    await _request('POST','/api/v1/creator/courses/'+course['id'].toString()+'/submit',body:{},accepted:{200});
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _linkChannel()=>_perform(() async {
    await _request('POST','/api/v1/creator/channels/youtube',body:{
      'externalChannelId':_channelId.text.trim(),'channelTitle':_channelTitle.text.trim(),
      'channelUrl':_channelUrl.text.trim()},accepted:{201});
    _channelId.clear();_channelTitle.clear();_channelUrl.clear();
    final r=await _request('GET','/api/v1/creator/channels');
    if(mounted)setState(()=>_channels=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _createPlaylist()=>_perform(() async {
    final created=await _request('POST','/api/v1/creator/playlists',body:{
      'title':_playlistTitle.text.trim(),'description':_playlistDescription.text.trim(),
      'sourceUrl':_playlistUrl.text.trim()},accepted:{201});
    _playlistTitle.clear();_playlistDescription.clear();_playlistUrl.clear();
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState((){
      _playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      _selectedPlaylistId=created['id']?.toString();_playlistItems=[];
    });
  });
  Future<void> _loadItems(String id) async {
    final r=await _request('GET','/api/v1/creator/playlists/$id/items');
    if(mounted)setState(()=>_playlistItems=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _addVideo()=>_perform(() async {
    final id=_selectedPlaylistId;if(id==null)return;
    await _request('POST','/api/v1/creator/playlists/$id/items',body:{
      'videoUrl':_videoUrl.text.trim(),'title':_videoTitle.text.trim(),
      'description':_videoDescription.text.trim()},accepted:{201});
    _videoUrl.clear();_videoTitle.clear();_videoDescription.clear();await _loadItems(id);
  });
  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final id=_selectedPlaylistId;
    if(id==null)return;
    final target=index+delta;
    if(target<0||target>=_playlistItems.length)return;
    final reordered=List<Map<String,dynamic>>.from(_playlistItems);
    final moved=reordered.removeAt(index);
    reordered.insert(target,moved);
    await _request('PUT','/api/v1/creator/playlists/$id/items/order',body:{
      'itemIds':reordered.map((item)=>item['id'].toString()).toList()
    },accepted:{204});
    await _loadItems(id);
  });
  Future<void> _submit(Map<String,dynamic> p)=>_perform(() async {
    await _request('POST','/api/v1/creator/playlists/'+p['id'].toString()+'/submit',body:{},accepted:{200});
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState(()=>_playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Widget _field(TextEditingController c,String label,{String? hint})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,decoration:InputDecoration(labelText:label,hintText:hint,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مساحة المدرس وصانع المحتوى'),
        actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(_workspace==null)...[
          const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
          _field(_educatorName,'الاسم الذي سيظهر للطلاب'),
          _field(_educatorBio,'نبذة تعريفية'),
          FilledButton.icon(onPressed:_busy?null:_saveEducatorProfile,
            icon:const Icon(Icons.person_add_alt_1),label:const Text('حفظ الملف التعريفي')),
          const Divider(height:28),
          const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
          const SizedBox(height:12),_field(_slug,'اسم الرابط العام',hint:'instructor-name'),
          FilledButton.icon(onPressed:_busy?null:_createWorkspace,
            icon:const Icon(Icons.add_business_outlined),label:const Text('إنشاء مساحة المدرس')),
        ]else...[
          Card(child:ListTile(leading:const Icon(Icons.storefront_outlined),
            title:Text(_workspace!['publicSlug']?.toString()??'مساحة صانع المحتوى'),
            subtitle:Text('الحالة: '+(_workspace!['status']?.toString()??'—')))),
          const SizedBox(height:16),
          Text('قنوات YouTube المرتبطة',style:Theme.of(context).textTheme.titleLarge),
          if(_channels.isEmpty)const Text('لم تربط قناة بعد.'),
          for(final ch in _channels)Card(child:ListTile(
            leading:const Icon(Icons.smart_display_outlined),
            title:Text(ch['channelTitle']?.toString()??'قناة YouTube'),
            subtitle:Text(ch['channelUrl']?.toString()??''))),
          _field(_channelTitle,'اسم القناة'),_field(_channelId,'معرّف القناة على YouTube'),
          _field(_channelUrl,'رابط القناة',hint:'https://www.youtube.com/@yourchannel'),
          FilledButton.icon(onPressed:_busy?null:_linkChannel,
            icon:const Icon(Icons.link),label:const Text('ربط قناة YouTube')),
          const Divider(height:32),
          Text('قوائم الدروس التعليمية',style:Theme.of(context).textTheme.titleLarge),
          _field(_playlistTitle,'عنوان قائمة الدروس'),_field(_playlistDescription,'وصف القائمة'),
          _field(_playlistUrl,'رابط قائمة YouTube',hint:'https://www.youtube.com/playlist?list=...'),
          FilledButton.icon(onPressed:_busy?null:_createPlaylist,
            icon:const Icon(Icons.playlist_add),label:const Text('إضافة قائمة دروس')),
          if(_playlists.isEmpty)const Text('لم تضف أي قائمة بعد.'),
          for(final p in _playlists)Card(child:ListTile(
            selected:p['id']?.toString()==_selectedPlaylistId,
            leading:const Icon(Icons.video_library_outlined),
            title:Text(p['title']?.toString()??'قائمة تعليمية'),
            subtitle:Text((p['status']?.toString()??'draft')+' • '+(p['verificationStatus']?.toString()??'unverified')),
            onTap:_busy?null:()async{setState(()=>_selectedPlaylistId=p['id'].toString());await _loadItems(p['id'].toString());},
            trailing:p['status']=='draft'?IconButton(tooltip:'إرسال للمراجعة',
              onPressed:_busy?null:()=>_submit(p),icon:const Icon(Icons.send_outlined)):const Icon(Icons.lock_outline))),
          if(_selectedPlaylistId!=null)...[
            const Divider(height:32),
            Text('محتوى القائمة المختارة',style:Theme.of(context).textTheme.titleLarge),
            if(_playlistItems.isEmpty)const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
            for(var index=0;index<_playlistItems.length;index++)
              ListTile(
                leading:const Icon(Icons.play_circle_outline),
                title:Text(_playlistItems[index]['title']?.toString()??'درس فيديو'),
                subtitle:Text(_playlistItems[index]['canonicalUrl']?.toString()??''),
                trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[
                  IconButton(tooltip:'تحريك لأعلى',onPressed:_busy||index==0?null:()=>_moveItem(index,-1),icon:const Icon(Icons.arrow_upward)),
                  IconButton(tooltip:'تحريك لأسفل',onPressed:_busy||index==_playlistItems.length-1?null:()=>_moveItem(index,1),icon:const Icon(Icons.arrow_downward)),
                ]),
                onTap:(){final uri=Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString()??'');if(uri!=null)launchUrl(uri,mode:LaunchMode.externalApplication);}),
            _field(_videoTitle,'عنوان الفيديو'),_field(_videoUrl,'رابط فيديو YouTube'),
            _field(_videoDescription,'وصف الفيديو'),
            FilledButton.icon(onPressed:_busy?null:_addVideo,
              icon:const Icon(Icons.add_link),label:const Text('إضافة فيديو إلى القائمة')),
          ],
        ],
      ]),
    ));
}

).hasMatch(currency)) {
        throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
      }
      final query = <String, String>{
        'page': '$nextPage',
        'pageSize': '$_pageSize',
        if (_providerKey.text.trim().isNotEmpty) 'providerKey': _providerKey.text.trim(),
        if (country.isNotEmpty) 'countryCode': country,
        if (currency.isNotEmpty) 'currencyCode': currency,
        if (_environment != null) 'environment': _environment!,
        if (_status != null) 'status': _status!,
      };
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/providers').replace(queryParameters: query),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      if (!mounted) return;
      setState(() {
        _items = (data['items'] as List? ?? const [])
            .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
        _page = (data['page'] as num?)?.toInt() ?? nextPage;
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _statusLabel(String value) => switch (value) {
    'disabled' => 'معطّل',
    'pending_setup' => 'بانتظار الإعداد',
    'testing' => 'قيد الاختبار',
    'active' => 'مفعّل',
    'suspended' => 'موقوف',
    _ => value,
  };

  @override
  Widget build(BuildContext context) {
    final pageCount = (_totalCount / _pageSize).ceil();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('دليل مزودي الدفع'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _busy ? null : () => _load(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('إعدادات الأهلية المسجلة للمزودين حسب السوق. وجود إعداد نشط لا يعني وحده اكتمال التعاقد أو التحقق القانوني أو تشغيل التحصيل الحقيقي.'),
            const SizedBox(height: 12),
            TextField(controller: _providerKey, decoration: const InputDecoration(labelText: 'مفتاح المزود', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: TextField(controller: _country, decoration: const InputDecoration(labelText: 'الدولة (مثل US)', border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _currency, decoration: const InputDecoration(labelText: 'العملة (مثل USD)', border: OutlineInputBorder()))),
            ]),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _environment,
              decoration: const InputDecoration(labelText: 'بيئة التشغيل', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem<String>(value: null, child: Text('كل البيئات')),
                DropdownMenuItem(value: 'sandbox', child: Text('Sandbox')),
                DropdownMenuItem(value: 'production', child: Text('Production')),
              ],
              onChanged: _busy ? null : (value) => setState(() => _environment = value),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _status,
              decoration: const InputDecoration(labelText: 'الحالة', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem<String>(value: null, child: Text('كل الحالات')),
                DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                DropdownMenuItem(value: 'pending_setup', child: Text('بانتظار الإعداد')),
                DropdownMenuItem(value: 'testing', child: Text('قيد الاختبار')),
                DropdownMenuItem(value: 'active', child: Text('مفعّل')),
                DropdownMenuItem(value: 'suspended', child: Text('موقوف')),
              ],
              onChanged: _busy ? null : (value) => setState(() => _status = value),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : () => _load(page: 1),
              icon: const Icon(Icons.search),
              label: const Text('تطبيق التصفية'),
            ),
            if (_error != null) Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
            if (_busy && _items.isEmpty) const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('عدد الإعدادات: $_totalCount'),
            ),
            if (!_busy && _items.isEmpty && _error == null)
              const Card(child: ListTile(title: Text('لا توجد إعدادات مطابقة للفلاتر.'))),
            ..._items.map((item) {
              final capabilities = item['capabilities'] is Map
                  ? Map<String, dynamic>.from(item['capabilities'] as Map)
                  : <String, dynamic>{};
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: Text('${item['providerKey'] ?? '—'} • ${item['countryCode'] ?? 'عام'} • ${item['currencyCode'] ?? 'كل العملات'}'),
                  subtitle: Text([
                    'البيئة: ${item['environment'] ?? '—'}',
                    'الحالة: ${_statusLabel('${item['status'] ?? ''}')}',
                    'مرجع بيانات اعتماد: ${item['hasCredentialsReference'] == true ? 'موجود' : 'غير موجود'}',
                    if (capabilities.isNotEmpty) 'القدرات: ${capabilities.entries.map((entry) => '${entry.key}=${entry.value}').join(', ')}',
                  ].join('\n')),
                  isThreeLine: true,
                ),
              );
            }),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('الصفحة $_page من ${pageCount == 0 ? 1 : pageCount}'),
                Row(children: [
                  IconButton(
                    tooltip: 'السابق',
                    onPressed: _busy || _page <= 1 ? null : () => _load(page: _page - 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  IconButton(
                    tooltip: 'التالي',
                    onPressed: _busy || _page >= pageCount ? null : () => _load(page: _page + 1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                ]),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AdminBillingReconciliationPage extends StatefulWidget {
  const AdminBillingReconciliationPage({super.key});
  @override
  State<AdminBillingReconciliationPage> createState() => _AdminBillingReconciliationPageState();
}

class _AdminBillingReconciliationPageState extends State<AdminBillingReconciliationPage> {
  Map<String, dynamic>? _report;
  String? _error;
  bool _busy = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/reconciliation?limit=100'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 30));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _report = Map<String, dynamic>.from(decoded as Map));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _metric(String title, dynamic value, IconData icon) => Card(
    child: ListTile(leading: Icon(icon), title: Text(title),
      trailing: Text('${value ?? 0}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
  );

  String _issueTitle(String type) => switch (type) {
    'captured_without_commission' => 'دفعة مسجلة دون قيد عمولة',
    'commission_without_payment' => 'قيد عمولة دون معاملة دفع',
    'duplicate_provider_transaction' => 'رقم معاملة مزود مكرر',
    'refund_over_gross' => 'المبلغ المسترد يتجاوز الإجمالي',
    _ => type,
  };

  @override
  Widget build(BuildContext context) {
    final issues = (_report?['issues'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مطابقة دفتر المدفوعات'), actions: [
        IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
      ]),
      body: _busy && _report == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                const Text('فحوصات داخلية للاتساق بين معاملات الدفع ودفتر عمولات المدرسين. لا تمثل هذه النتائج تأكيداً من مزود الدفع أو البنك.',
                  style: TextStyle(color: Colors.grey)),
                if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
                if (_report != null) ...[
                  _metric('دفعات دون قيد عمولة', _report!['capturedWithoutCommissionCount'], Icons.receipt_long),
                  _metric('عمولات دون معاملة دفع', _report!['commissionWithoutPaymentCount'], Icons.account_balance_wallet_outlined),
                  _metric('مراجع مزود مكررة', _report!['duplicateProviderTransactionCount'], Icons.content_copy),
                  _metric('قيود عمولة مكررة', _report!['duplicateCommissionEntryCount'], Icons.library_add_check_outlined),
                  _metric('توزيع عمولة غير متوازن', _report!['commissionSplitMismatchCount'], Icons.balance_outlined),
                  _metric('استردادات أعلى من الإجمالي', _report!['refundOverGrossCount'], Icons.warning_amber),
                  const SizedBox(height: 12),
                  Text('الحالات التي تحتاج مراجعة (${issues.length})', style: Theme.of(context).textTheme.titleMedium),
                  if (issues.isEmpty) const Card(child: ListTile(leading: Icon(Icons.check_circle_outline),
                    title: Text('لم تُكتشف حالات ضمن الفحوصات الحالية.'))),
                  ...issues.map((issue) => Card(child: ListTile(
                    leading: const Icon(Icons.report_gmailerrorred_outlined),
                    title: Text(_issueTitle('${issue['type'] ?? ''}')),
                    subtitle: Text([
                      if (issue['transactionId'] != null) 'المعاملة: ${issue['transactionId']}',
                      if (issue['providerKey'] != null) 'المزود: ${issue['providerKey']}',
                      if (issue['providerTransactionId'] != null) 'مرجع المزود: ${issue['providerTransactionId']}',
                      if (issue['currencyCode'] != null) 'العملة: ${issue['currencyCode']}',
                      if (issue['amountMinor'] != null) 'المبلغ بأصغر وحدة: ${issue['amountMinor']}',
                      if (issue['relatedCount'] != null) 'عدد السجلات: ${issue['relatedCount']}',
                    ].join(' • ')),
                  ))),
                  if (_report!['truncated'] == true)
                    const Padding(padding: EdgeInsets.all(8), child: Text('تم عرض أول 100 حالة فقط؛ استخدم واجهة API لرفع حد العرض حتى 500.')),
                ],
              ]),
            ),
    );
  }
}

class AdminPaymentTransactionsPage extends StatefulWidget {
  const AdminPaymentTransactionsPage({super.key});
  @override
  State<AdminPaymentTransactionsPage> createState() => _AdminPaymentTransactionsPageState();
}

class _AdminPaymentTransactionsPageState extends State<AdminPaymentTransactionsPage> {
  final _currency = TextEditingController();
  final _createdFrom = TextEditingController();
  final _createdTo = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  String? _status;
  String? _error;
  bool _busy = false;
  int _page = 1;
  int _totalCount = 0;
  static const int _pageSize = 25;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() {
    _currency.dispose();
    _createdFrom.dispose();
    _createdTo.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final nextPage = page ?? _page;
      final fromText = _createdFrom.text.trim();
      final toText = _createdTo.text.trim();
      final fromDate = fromText.isEmpty ? null : DateTime.tryParse(fromText);
      final toDate = toText.isEmpty ? null : DateTime.tryParse(toText);
      if ((fromText.isNotEmpty && fromDate == null) || (toText.isNotEmpty && toDate == null)) {
        throw Exception('أدخل التاريخ بصيغة ISO-8601 مثل 2026-12-01T00:00:00Z.');
      }
      if (fromDate != null && toDate != null &&
          (fromDate.toUtc().isAfter(toDate.toUtc()) ||
           toDate.toUtc().difference(fromDate.toUtc()) > const Duration(days: 366))) {
        throw Exception('نطاق التاريخ غير صحيح أو يتجاوز 366 يوماً.');
      }
      final query = <String, String>{
        'page': '$nextPage',
        'pageSize': '$_pageSize',
        if (_status != null) 'status': _status!,
        if (_currency.text.trim().isNotEmpty) 'currencyCode': _currency.text.trim().toUpperCase(),
        if (fromDate != null) 'createdFrom': fromDate.toUtc().toIso8601String(),
        if (toDate != null) 'createdTo': toDate.toUtc().toIso8601String(),
      };
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/transactions').replace(queryParameters: query),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      if (mounted) setState(() {
        _items = (data['items'] as List? ?? const []).whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
        _page = (data['page'] as num?)?.toInt() ?? nextPage;
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final fromText = _createdFrom.text.trim();
      final toText = _createdTo.text.trim();
      final fromDate = fromText.isEmpty ? null : DateTime.tryParse(fromText);
      final toDate = toText.isEmpty ? null : DateTime.tryParse(toText);
      if ((fromText.isNotEmpty && fromDate == null) || (toText.isNotEmpty && toDate == null)) {
        throw Exception('أدخل التاريخ بصيغة ISO-8601 صحيحة قبل التصدير.');
      }
      if (fromDate != null && toDate != null &&
          (fromDate.toUtc().isAfter(toDate.toUtc()) ||
           toDate.toUtc().difference(fromDate.toUtc()) > const Duration(days: 366))) {
        throw Exception('نطاق التاريخ غير صحيح أو يتجاوز 366 يوماً.');
      }
      final baseQuery = <String, String>{
        'pageSize': '100',
        if (_status != null) 'status': _status!,
        if (_currency.text.trim().isNotEmpty) 'currencyCode': _currency.text.trim().toUpperCase(),
        if (fromDate != null) 'createdFrom': fromDate.toUtc().toIso8601String(),
        if (toDate != null) 'createdTo': toDate.toUtc().toIso8601String(),
      };
      final all = <Map<String, dynamic>>[];
      int total = 0;
      for (var page = 1; page <= 50; page++) {
        final response = await http.get(
          Uri.parse('$apiBaseUrl/api/v1/admin/billing/transactions')
              .replace(queryParameters: {...baseQuery, 'page': '$page'}),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20));
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (response.statusCode != 200) {
          throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
        }
        final data = Map<String, dynamic>.from(decoded as Map);
        total = (data['totalCount'] as num?)?.toInt() ?? 0;
        if (total > 5000) throw Exception('عدد النتائج يتجاوز 5000؛ ضيّق نطاق التصفية ثم أعد التصدير.');
        all.addAll((data['items'] as List? ?? const [])
            .whereType<Map>().map((item) => Map<String, dynamic>.from(item)));
        if (all.length >= total || (data['items'] as List? ?? const []).isEmpty) break;
      }
      String csv(dynamic value) {
        final text = value?.toString() ?? '';
        return '"${text.replaceAll('"', '""')}"';
      }
      final rows = <String>[
        ['id', 'status', 'provider', 'learner_email', 'creator_profile_id',
          'currency', 'gross_amount_minor', 'refunded_amount_minor',
          'provider_transaction_id', 'created_at', 'updated_at'].map(csv).join(','),
        ...all.map((item) => [
          item['id'], item['status'], item['providerKey'], item['learnerEmail'],
          item['creatorProfileId'], item['currencyCode'], item['grossAmountMinor'],
          item['refundedAmountMinor'], item['providerTransactionId'],
          item['createdAt'], item['updatedAt'],
        ].map(csv).join(',')),
      ];
      await Clipboard.setData(ClipboardData(text: rows.join('\r\n')));
      if (mounted) setState(() => _error = null);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم نسخ ${all.length} معاملة بصيغة CSV إلى الحافظة.')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(dynamic amount, dynamic currency) =>
      '${(amount as num?)?.toInt() ?? 0} ${currency ?? ''}';

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سجل المعاملات المالية'),
        actions: [IconButton(onPressed: _busy ? null : () => _load(), icon: const Icon(Icons.refresh))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('سجل المعاملات المسجلة لدى المنصة. بيئة الدفع الحالية تجريبية ولا تعني أن بوابة دفع حقيقية مفعّلة.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _status,
            decoration: const InputDecoration(labelText: 'حالة المعاملة', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem<String>(value: null, child: Text('كل الحالات')),
              DropdownMenuItem(value: 'created', child: Text('منشأة')),
              DropdownMenuItem(value: 'pending', child: Text('قيد الانتظار')),
              DropdownMenuItem(value: 'authorized', child: Text('مصرح بها')),
              DropdownMenuItem(value: 'captured', child: Text('محصلة')),
              DropdownMenuItem(value: 'failed', child: Text('فاشلة')),
              DropdownMenuItem(value: 'cancelled', child: Text('ملغاة')),
              DropdownMenuItem(value: 'partially_refunded', child: Text('مستردة جزئياً')),
              DropdownMenuItem(value: 'refunded', child: Text('مستردة')),
            ],
            onChanged: _busy ? null : (value) => setState(() => _status = value),
          ),
          const SizedBox(height: 10),
          TextField(controller: _currency, textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'رمز العملة (اختياري مثل USD)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _createdFrom,
            decoration: const InputDecoration(labelText: 'من تاريخ ISO-8601 (شامل)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _createdTo,
            decoration: const InputDecoration(labelText: 'إلى تاريخ ISO-8601 (غير شامل)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: _busy ? null : () => _load(page: 1),
            icon: const Icon(Icons.filter_alt), label: const Text('تطبيق التصفية')),
          OutlinedButton.icon(onPressed: _busy ? null : _exportCsv,
            icon: const Icon(Icons.file_download_outlined), label: const Text('تصدير النتائج CSV')),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
          Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('عدد النتائج: $_totalCount • الصفحة $_page')),
          if (!_busy && _items.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد معاملات مطابقة.'))),
          for (final item in _items)
            Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_money(item['grossAmountMinor'], item['currencyCode']),
                  style: Theme.of(context).textTheme.titleMedium),
                Text('الحالة: ${item['status']} • المزود: ${item['providerKey']}'),
                if (item['learnerEmail'] != null) SelectableText('بريد المتعلم: ${item['learnerEmail']}'),
                if (item['creatorProfileId'] != null) SelectableText('معرّف مساحة المدرس: ${item['creatorProfileId']}'),
                Text('المبلغ المسترد: ${_money(item['refundedAmountMinor'], item['currencyCode'])}'),
                if (item['providerTransactionId'] != null) SelectableText('مرجع المزود: ${item['providerTransactionId']}'),
                SelectableText('معرّف المعاملة: ${item['id']}'),
                Text('تاريخ الإنشاء: ${item['createdAt']}'),
              ],
            ))),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            OutlinedButton.icon(onPressed: _busy || _page <= 1 ? null : () => _load(page: _page - 1),
              icon: const Icon(Icons.chevron_right), label: const Text('الأحدث')),
            Text('$_page / ${(_totalCount / _pageSize).ceil().clamp(1, 999999)}'),
            OutlinedButton.icon(onPressed: _busy || _page * _pageSize >= _totalCount ? null : () => _load(page: _page + 1),
              icon: const Icon(Icons.chevron_left), label: const Text('الأقدم')),
          ]),
        ],
      ),
    ),
  );
}

class AdminPayoutReviewPage extends StatefulWidget {
  const AdminPayoutReviewPage({super.key});

  @override
  State<AdminPayoutReviewPage> createState() => _AdminPayoutReviewPageState();
}

class _AdminPayoutReviewPageState extends State<AdminPayoutReviewPage> {
  final _providerReference = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerReference.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _items = (decoded as List)
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String id, String status) async {
    if (_busy) return;
    if (status == 'paid') {
      setState(() => _error = 'تأكيد الدفع غير متاح حتى ربط مزود تحويل فعلي والتحقق من نتيجة التحويل.');
      return;
    }
    final reference = _providerReference.text.trim();
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'status': status,
          'providerPayoutReference': reference.isEmpty ? null : reference,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم تحديث طلب السحب إلى الحالة: ${decoded['status'] ?? status}');
      await _loadAfterReview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterReview() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && mounted) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
        setState(() => _items = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // The mutation result is already confirmed; retain the current queue if refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات سحب المدرسين'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'يمكن مراجعة الطلبات والموافقة عليها أو رفضها وبدء معالجتها. تأكيد حالة «مدفوع» معطّل حالياً حتى يتوفر تكامل تحويل فعلي يتحقق من نتيجة المزود؛ إدخال مرجع يدوي لا يثبت وصول الأموال.',
          ),
          const SizedBox(height: 12),
          _field(_providerReference, 'مرجع متابعة اختياري لدى مزود التحويل'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
          if (_message != null)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
          if (!_busy && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد طلبات سحب مفتوحة حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['amountMinor']} ${item['currencyCode']} • ${item['status']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText('المدرس: ${item['creatorProfileId']}'),
                    SelectableText('المزود: ${item['payoutProvider']}'),
                    SelectableText('مرجع الوجهة: ${item['destinationReference']}'),
                    Text('تاريخ الطلب: ${item['createdAt']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'under_review'),
                          child: const Text('قيد المراجعة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'approved'),
                          child: const Text('موافقة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'rejected'),
                          child: const Text('رفض'),
                        ),
                        if (item['status'] == 'approved')
                          OutlinedButton(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'processing'),
                            child: const Text('بدء تنفيذ التحويل'),
                          ),
                        if (item['status'] == 'processing') ...[
                          OutlinedButton(
                            onPressed: _busy ? null : () => _review(item['id'].toString(), 'failed'),
                            child: const Text('تعذّر التحويل'),
                          ),
                          const Chip(
                            avatar: Icon(Icons.lock_outline, size: 16),
                            label: Text('تأكيد الدفع غير متاح قبل تكامل المزود'),
                          ),
                        ],
                        if (['requested', 'under_review', 'approved'].contains(item['status']))
                          OutlinedButton(
                            onPressed: _busy ? null : () => _review(item['id'].toString(), 'cancelled'),
                            child: const Text('إلغاء الطلب'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}

class AdminAuditLogPage extends StatefulWidget {
  const AdminAuditLogPage({super.key});

  @override
  State<AdminAuditLogPage> createState() => _AdminAuditLogPageState();
}

class _AdminAuditLogPageState extends State<AdminAuditLogPage> {
  final _academyId = TextEditingController();
  final _action = TextEditingController();
  final _resourceType = TextEditingController();
  final _actorEmail = TextEditingController();
  final _createdFrom = TextEditingController();
  final _createdTo = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  int _page = 1;
  int _pageSize = 50;
  int _totalCount = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _academyId.dispose();
    _action.dispose();
    _resourceType.dispose();
    _actorEmail.dispose();
    _createdFrom.dispose();
    _createdTo.dispose();
    super.dispose();
  }

  Future<void> _exportCsv() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final query = <String, String>{};
      final academyId = _academyId.text.trim();
      final action = _action.text.trim();
      final resourceType = _resourceType.text.trim();
      final actorEmail = _actorEmail.text.trim();
      final createdFrom = _createdFrom.text.trim();
      final createdTo = _createdTo.text.trim();
      if (academyId.isNotEmpty) query['academyId'] = academyId;
      if (action.isNotEmpty) query['action'] = action;
      if (resourceType.isNotEmpty) query['resourceType'] = resourceType;
      if (actorEmail.isNotEmpty) query['actorEmail'] = actorEmail;
      if (createdFrom.isNotEmpty) query['createdFrom'] = createdFrom;
      if (createdTo.isNotEmpty) query['createdTo'] = createdTo;
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/audit-events/export')
          .replace(queryParameters: query);
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        String message = 'HTTP ${response.statusCode}';
        try {
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map) {
            message = decoded['detail']?.toString() ??
                decoded['title']?.toString() ??
                decoded['code']?.toString() ??
                message;
          }
        } catch (_) {}
        throw Exception(message);
      }
      final csv = utf8.decode(response.bodyBytes, allowMalformed: true)
          .replaceFirst('\uFEFF', '');
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم نسخ ملف CSV إلى الحافظة')),
        );
      }
    } catch (error) {
      if (mounted) setState(() =>
          _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load({bool resetPage = false}) async {
    if (_busy) return;
    if (resetPage) _page = 1;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
      final query = <String, String>{
        'page': _page.toString(),
        'pageSize': _pageSize.toString(),
      };
      final academyId = _academyId.text.trim();
      final action = _action.text.trim();
      if (academyId.isNotEmpty) query['academyId'] = academyId;
      if (action.isNotEmpty) query['action'] = action;
      final resourceType = _resourceType.text.trim();
      if (resourceType.isNotEmpty) query['resourceType'] = resourceType;
      final actorEmail = _actorEmail.text.trim();
      if (actorEmail.isNotEmpty) query['actorEmail'] = actorEmail;
      final createdFrom = _createdFrom.text.trim();
      final createdTo = _createdTo.text.trim();
      if (createdFrom.isNotEmpty) query['createdFrom'] = createdFrom;
      if (createdTo.isNotEmpty) query['createdTo'] = createdTo;
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/audit-events')
          .replace(queryParameters: query);
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (decoded is! Map) throw const FormatException('صيغة سجل التدقيق غير صحيحة');
      final items = (decoded['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) setState(() {
        _items = items;
        _totalCount = (decoded['totalCount'] as num?)?.toInt() ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() =>
          _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _metadataText(dynamic raw) {
    if (raw is! String || raw.isEmpty) return '{}';
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('سجل التدقيق الإداري'),
        actions: [
          IconButton(
            tooltip: 'تحديث السجل',
            onPressed: _busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'يعرض هذا السجل العمليات الإدارية المسجلة في المنصة. اترك معرّف الأكاديمية فارغاً لعرض السجل العام عند الدخول بصلاحية المدير العام.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _academyId,
            decoration: const InputDecoration(
              labelText: 'معرّف الأكاديمية (اختياري للمدير العام)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _action,
            decoration: const InputDecoration(
              labelText: 'تصفية حسب نوع العملية (اختياري)',
              hintText: 'مثال: course.updated',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _resourceType,
            decoration: const InputDecoration(
              labelText: 'نوع المورد (اختياري)',
              hintText: 'مثال: course أو lesson أو membership',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _actorEmail,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني لمنفذ العملية (اختياري)',
              hintText: 'admin@example.com',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _createdFrom,
            decoration: const InputDecoration(
              labelText: 'من تاريخ ووقت (ISO 8601 اختياري)',
              hintText: '2026-12-01T00:00:00Z',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _createdTo,
            decoration: const InputDecoration(
              labelText: 'إلى تاريخ ووقت (ISO 8601 اختياري، غير شامل)',
              hintText: '2026-12-07T00:00:00Z',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _load(resetPage: true),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : () => _load(resetPage: true),
            icon: const Icon(Icons.filter_alt_outlined),
            label: const Text('تطبيق التصفية'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _exportCsv,
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('تصدير النتائج إلى CSV ونسخها'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          const SizedBox(height: 8),
          Text('عدد الأحداث المطابقة: $_totalCount'),
          if (!_busy && _items.isEmpty && _error == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد أحداث ضمن هذا النطاق.')),
            ),
          for (final item in _items)
            Card(
              child: ExpansionTile(
                leading: const Icon(Icons.history),
                title: Text(item['action']?.toString() ?? 'عملية إدارية'),
                subtitle: Text(
                  '${item['createdAt'] ?? ''} • ${item['actorEmail'] ?? item['actorUserId'] ?? 'منفذ غير معروف'}',
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: SelectableText(
                      'الأكاديمية: ${item['academyId'] ?? 'عام'}\n'
                      'نوع المورد: ${item['resourceType'] ?? '-'}\n'
                      'معرّف المورد: ${item['resourceId'] ?? '-'}',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: SelectableText('البيانات الوصفية:\n${_metadataText(item['metadataJson'])}'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _busy || _page <= 1
                    ? null
                    : () { setState(() => _page--); _load(); },
                icon: const Icon(Icons.chevron_right),
                label: const Text('الأحدث'),
              ),
              const SizedBox(width: 12),
              Text('صفحة $_page'),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _busy || _page * _pageSize >= _totalCount
                    ? null
                    : () { setState(() => _page++); _load(); },
                icon: const Icon(Icons.chevron_left),
                label: const Text('الأقدم'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _academyId = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _userEmail = TextEditingController();
  final _userPassword = TextEditingController();
  final _userAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _commissionCreatorId = TextEditingController();
  final _commissionCountry = TextEditingController();
  final _commissionBasisPoints = TextEditingController(text: '1500');
  final _providerCountry = TextEditingController();
  final _providerCurrency = TextEditingController(text: 'USD');
  final _billingPlanKey = TextEditingController();
  final _billingPlanNameAr = TextEditingController();
  final _billingPlanNameEn = TextEditingController();
  final _billingPlanId = TextEditingController();
  final _billingPriceCountry = TextEditingController();
  final _billingPriceCurrency = TextEditingController(text: 'USD');
  final _billingPriceAmountMinor = TextEditingController();
  final _billingPriceReason = TextEditingController();
  String _billingInterval = 'monthly';
  String _billingPriceProvider = 'web';
  String _commissionProductType = 'course';
  String _sandboxProviderStatus = 'disabled';
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _membershipRole = 'student';
  int _courseVersion = 1;
  bool _busy = false;
  String? _message;
  late Future<Catalogue> _adminCatalogue;

  @override
  void initState() {
    super.initState();
    _adminCatalogue = _loadAdminCatalogue();
  }

  Future<Catalogue> _loadAdminCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الإدارة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return Catalogue.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  @override
  void dispose() {
    for (final controller in [
      _academyId, _academyAr, _academyEn, _userEmail, _userPassword,
      _userAcademy, _courseId, _courseTitleAr, _courseTitleEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _commissionCreatorId, _commissionCountry, _commissionBasisPoints,
      _providerCountry, _providerCurrency,
      _billingPlanKey, _billingPlanNameAr, _billingPlanNameEn, _billingPlanId,
      _billingPriceCountry, _billingPriceCurrency, _billingPriceAmountMinor, _billingPriceReason,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBillingPlan() => _run(() async {
    final key = _billingPlanKey.text.trim().toLowerCase();
    final nameAr = _billingPlanNameAr.text.trim();
    final nameEn = _billingPlanNameEn.text.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(key)) {
      throw Exception('مفتاح الخطة يجب أن يكون من 2 إلى 64 حرفاً لاتينياً أو رقماً أو - أو _.');
    }
    if (nameAr.length < 2 || nameEn.length < 2) {
      throw Exception('أدخل اسم الخطة بالعربية والإنجليزية.');
    }
    final result = await _post('/api/v1/admin/billing/plans', {
      'planKey': key,
      'displayName': {'ar': nameAr, 'en': nameEn},
      'billingInterval': _billingInterval,
    });
    _billingPlanId.text = result['id']?.toString() ?? '';
    if (mounted) setState(() => _message =
        'تم إنشاء الخطة. معرّفها: ${_billingPlanId.text}. استخدمه لتحديد أسعار البلدان والعملات.');
  });

  Future<void> _saveBillingPrice() => _run(() async {
    final planId = _billingPlanId.text.trim();
    final country = _billingPriceCountry.text.trim().toUpperCase();
    final currency = _billingPriceCurrency.text.trim().toUpperCase();
    final amount = int.tryParse(_billingPriceAmountMinor.text.trim());
    final reason = _billingPriceReason.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(planId)) throw Exception('أدخل معرّف خطة UUID صحيحاً.');
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
    }
    if (amount == null || amount < 0) throw Exception('أدخل السعر بأصغر وحدة للعملة.');
    if (reason.length < 3 || reason.length > 500) {
      throw Exception('اكتب سبب تغيير السعر (3 إلى 500 محرف).');
    }
    await _post('/api/v1/admin/billing/plans/$planId/prices', {
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'amountMinor': amount,
      'provider': _billingPriceProvider,
      'providerProductId': null,
      'reason': reason,
    });
    if (mounted) setState(() => _message =
        'تم حفظ السعر: $amount بوحدات العملة الصغرى من $currency' +
        (country.isEmpty ? ' (افتراضي).' : ' — $country.'));
  });

  Future<void> _saveCommissionRule() => _run(() async {
    final rawCreatorId = _commissionCreatorId.text.trim();
    final creatorId = rawCreatorId.isEmpty ? null : rawCreatorId;
    if (creatorId != null && !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(creatorId)) {
      throw Exception('معرّف المدرس يجب أن يكون UUID صحيحاً أو يترك فارغاً كقاعدة عامة.');
    }
    final basisPoints = int.tryParse(_commissionBasisPoints.text.trim());
    if (basisPoints == null || basisPoints < 0 || basisPoints > 10000) {
      throw Exception('أدخل نسبة عمولة بين 0 و10000 نقطة أساس.');
    }
    await _post('/api/v1/admin/billing/commission-rules', {
      'creatorProfileId': creatorId,
      'countryCode': _commissionCountry.text.trim().isEmpty
          ? null : _commissionCountry.text.trim().toUpperCase(),
      'productType': _commissionProductType,
      'commissionBasisPoints': basisPoints,
    });
    if (mounted) setState(() => _message =
        'تم حفظ قاعدة العمولة: ${(basisPoints / 100).toStringAsFixed(2)}%');
  });

  Future<void> _saveSandboxProvider() => _run(() async {
    final country = _providerCountry.text.trim().toUpperCase();
    final currency = _providerCurrency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف مثل USD أو TRY.');
    }
    final result = await _post('/api/v1/admin/billing/providers', {
      'providerKey': 'sandbox',
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'environment': 'sandbox',
      'status': _sandboxProviderStatus,
      'credentialsSecretReference': null,
      'capabilities': {
        'checkout': true,
        'refunds': true,
        'payouts': false,
        'mode': 'simulated_only',
      },
    });
    if (mounted) setState(() => _message =
        'تم حفظ إعداد sandbox للبلد ${country.isEmpty ? 'الافتراضي' : country} والعملة $currency. لا توجد حركة أموال حقيقية. الحالة: ${result['status']}');
  });

  Future<void> _createAcademy() => _run(() async {
    final result = await _post('/api/v1/admin/academies', {
      'id': _academyId.text.trim(),
      'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
      'stage': _stage,
      'registrationMode': _registrationMode,
    });
    if (mounted) setState(() {
      _message = 'تم إنشاء الأكاديمية ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createUser() => _run(() async {
    final result = await _post('/api/v1/admin/users', {
      'email': _userEmail.text.trim(),
      'password': _userPassword.text,
      'academyId': _userAcademy.text.trim(),
      'role': _membershipRole,
      'status': 'active',
    });
    if (mounted) setState(() => _message = 'تم إنشاء الحساب ${result['email']} بدور ${result['academyRole']}');
  });

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim();
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': '', 'en': ''},
      'academic': {
        'stage': _stage,
        'gradeOrYear': null,
        'subjectId': id,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    });
    _courseVersion = result['contentVersion'] as int? ?? 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء الدورة ${result['id']} كمسودة خاصة';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createLevel() => _run(() async {
    final levelId = _levelId.text.trim();
    final result = await _post(
      '/api/v1/admin/academies/${_academyId.text.trim()}/courses/${_courseId.text.trim()}/levels',
      {
        'expectedCourseVersion': _courseVersion,
        'level': {
          'schemaVersion': '1.0.0',
          'documentType': 'level',
          'id': levelId,
          'courseId': _courseId.text.trim(),
          'title': {'ar': _levelTitleAr.text.trim(), 'en': _levelTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'units': [
            {
              'id': '${levelId}-unit-01',
              'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
              'order': 1000,
              'lessons': [],
            }
          ],
          'assessments': [],
          'liveSessions': [],
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        },
      },
    );
    _courseVersion += 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء المستوى ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Widget _field(TextEditingController controller, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إدارة الأكاديميات والمناهج')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _section('خطط اشتراك المنصة وأسعارها', [
                const Text(
                  'المدير العام وحده يستطيع إنشاء الخطط وتحديد أسعارها. تحفظ الأسعار بحسب البلد والعملة ومزود المتجر. استخدم أصغر وحدة للعملة (مثلاً 1000 = 10.00 في العملات ذات منزلتين عشريتين).',
                ),
                _field(_billingPlanKey, 'مفتاح الخطة (مثل learner_monthly)'),
                _field(_billingPlanNameAr, 'اسم الخطة بالعربية'),
                _field(_billingPlanNameEn, 'اسم الخطة بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _billingInterval,
                  decoration: const InputDecoration(labelText: 'دورية الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('شهري')),
                    DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
                    DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingInterval = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createBillingPlan,
                  icon: const Icon(Icons.add_card),
                  label: const Text('إنشاء خطة اشتراك'),
                ),
                _field(_billingPlanId, 'معرّف الخطة UUID (يُملأ بعد الإنشاء)'),
                _field(_billingPriceCountry, 'رمز البلد (اختياري — اتركه عاماً إن لزم)'),
                _field(_billingPriceCurrency, 'رمز العملة (3 أحرف)'),
                _field(_billingPriceAmountMinor, 'السعر بأصغر وحدة للعملة', keyboard: TextInputType.number),
                _field(_billingPriceReason, 'سبب إنشاء السعر أو تغييره'),
                DropdownButtonFormField<String>(
                  value: _billingPriceProvider,
                  decoration: const InputDecoration(labelText: 'قناة الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'web', child: Text('الويب')),
                    DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
                    DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
                    DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingPriceProvider = value ?? 'web'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveBillingPrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر الخطة'),
                ),
              ]),
              _section('مطابقة دفتر المدفوعات', [
                const Text('اكتشف حالات عدم الاتساق بين معاملات الدفع وعمولات المدرسين ومراجع مزودي الدفع والاستردادات.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminBillingReconciliationPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('فتح تقرير المطابقة'),
                ),
              ]),
              _section('المعاملات المالية', [
                const Text('استعرض سجل معاملات السوق مع تصفية حسب حالة الدفع والعملة ومراجعة مراجع المزود والمبالغ المستردة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPaymentTransactionsPage(),
                  )),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('فتح سجل المعاملات المالية'),
                ),
              ]),
              _section('طلبات سحب المدرسين', [
                const Text('راجع طلبات السحب وحدث حالتها. لا تؤكد الدفع إلا بعد تنفيذ التحويل خارج المنصة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPayoutReviewPage(),
                  )),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('مراجعة طلبات السحب'),
                ),
              ]),
              _section('سجل التدقيق الإداري', [
                const Text('تتبّع عمليات الإدارة مع تصفية حسب الأكاديمية ونوع العملية، مع إظهار هوية المنفذ والبيانات المرتبطة بالحدث.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminAuditLogPage(),
                  )),
                  icon: const Icon(Icons.history),
                  label: const Text('فتح سجل التدقيق'),
                ),
              ]),
              _section('السوق التعليمي: العمولات ومزود الدفع التجريبي', [
                const Text(
                  'اضبط عمولة المنصة حسب نوع المنتج والبلد أو المدرس. اترك البلد ومعرّف المدرس فارغين لتكوين قاعدة عامة. النسبة بالنقاط الأساسية: 1500 = 15%.',
                ),
                _field(_commissionCreatorId, 'معرّف مساحة المدرس (اختياري — UUID)'),
                _field(_commissionCountry, 'رمز الدولة (اختياري — حرفان مثل SY أو TR)'),
                DropdownButtonFormField<String>(
                  value: _commissionProductType,
                  decoration: const InputDecoration(labelText: 'نوع المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'course', child: Text('دورة')),
                    DropdownMenuItem(value: 'subscription', child: Text('اشتراك')),
                    DropdownMenuItem(value: 'live_session', child: Text('جلسة مباشرة')),
                    DropdownMenuItem(value: 'digital_resource', child: Text('مورد رقمي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _commissionProductType = value ?? 'course'),
                ),
                const SizedBox(height: 12),
                _field(_commissionBasisPoints, 'العمولة بالنقاط الأساسية (0 إلى 10000)'),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveCommissionRule,
                  icon: const Icon(Icons.percent),
                  label: const Text('حفظ قاعدة العمولة'),
                ),
                const Divider(height: 28),
                const Text(
                  'تهيئة الدفع التجريبي فقط. هذا لا يفعّل أي مزود دفع حقيقي ولا ينفّذ تحويلات مالية.',
                ),
                _field(_providerCountry, 'رمز الدولة (اختياري)'),
                _field(_providerCurrency, 'رمز العملة (3 أحرف)'),
                DropdownButtonFormField<String>(
                  value: _sandboxProviderStatus,
                  decoration: const InputDecoration(labelText: 'حالة sandbox'),
                  items: const [
                    DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                    DropdownMenuItem(value: 'active', child: Text('مفعّل للاختبار المحاكى')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _sandboxProviderStatus = value ?? 'disabled'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveSandboxProvider,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('حفظ إعداد الدفع التجريبي'),
                ),
              ]),
              _section('اعتماد ملفات المدرّسين المستقلين', [
                const Text('راجع الملفات التعريفية للمدرّسين المستقلين واعتمدها قبل ظهورها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const EducatorProfileReviewPage(),
                  )),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('مراجعة ملفات المدرّسين'),
                ),
              ]),
              _section('طلبات المدرسين وصناع المحتوى', [
                const Text('راجع طلبات إنشاء مساحات المدرسين المستقلين وقنوات المحتوى قبل تفعيلها.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorWorkspaceReviewPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('مراجعة طلبات مساحات المدرسين'),
                ),
              ]),
              _section('مراجعة الدورات والقوائم المستقلة', [
                const Text('راجع الدورات وقوائم YouTube التي أرسلها المدرسون وصناع المحتوى قبل نشرها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorContentReviewPage(),
                  )),
                  icon: const Icon(Icons.rate_review_outlined),
                  label: const Text('مراجعة الدورات والقوائم التعليمية'),
                ),
              ]),
              _section('المحتوى الحالي وإدارته', [
                FutureBuilder<Catalogue>(
                  future: _adminCatalogue,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Text('تعذر تحميل المحتوى: ${snapshot.error}');
                    }
                    final catalogue = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${catalogue.academies.length} أكاديمية • ${catalogue.courses.length} دورة'),
                        const SizedBox(height: 8),
                        for (final course in catalogue.courses)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                            subtitle: Text('${course['academyId']} • ${course['status']} • ${course['reviewStatus']}'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(
                                academyId: course['academyId'].toString(),
                                courseId: course['id'].toString(),
                              ),
                            )),
                          ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _adminCatalogue = _loadAdminCatalogue()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث الفهرس'),
                ),
              ]),
              _section('1. إنشاء أكاديمية', [
                _field(_academyId, 'معرّف الأكاديمية (مثال: languages)'),
                _field(_academyAr, 'اسم الأكاديمية بالعربية'),
                _field(_academyEn, 'اسم الأكاديمية بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _stage,
                  decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                  items: const [
                    DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                    DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                    DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                    DropdownMenuItem(value: 'professional', child: Text('الدورات المهنية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _registrationMode,
                  decoration: const InputDecoration(labelText: 'سياسة التسجيل'),
                  items: const [
                    DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                    DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                    DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _registrationMode = value ?? 'approval'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createAcademy, child: const Text('إنشاء الأكاديمية')),
              ]),
              _section('2. إنشاء حساب وإسناده إلى أكاديمية', [
                _field(_userEmail, 'البريد الإلكتروني'),
                _field(_userPassword, 'كلمة مرور مؤقتة (12 محرفاً على الأقل)', secret: true),
                _field(_userAcademy, 'معرّف الأكاديمية'),
                DropdownButtonFormField<String>(
                  value: _membershipRole,
                  decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                    DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _membershipRole = value ?? _membershipRole),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createUser, child: const Text('إنشاء الحساب')),
              ]),
              _section('3. إنشاء دورة', [
                _field(_courseId, 'معرّف الدورة'),
                _field(_courseTitleAr, 'اسم الدورة بالعربية'),
                _field(_courseTitleEn, 'اسم الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                Text('إصدار الدورة المتوقع: $_courseVersion'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createLevel, child: const Text('إنشاء المستوى')),
              ]),
              if (_busy) const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              if (_message != null)
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_message!),
                )),
            ],
          ),
        ),
      );
}



class _LearningMetric extends StatelessWidget {
  const _LearningMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      );
}

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({super.key});

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  Map<String, String> _courseTitles = {};
  String? _certificateRequestingFor;
  late Future<List<Map<String, dynamic>>> _certificates;
  bool _recommendationsLoading = false;
  bool _recommendationsLoaded = false;
  List<Map<String, dynamic>> _recommendations = [];
  String? _recommendationError;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل شهاداتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الشهادات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدورات غير صحيحة');
    final enrollments = decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        titles[key] = _localizedText(course['title']) ?? course['id'].toString();
      }
      if (mounted) setState(() => _courseTitles = titles);
    } catch (_) {
      // Progress remains available even if the public catalogue is temporarily offline.
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    final refreshed = _loadEnrollments();
    final refreshedCertificates = _loadCertificates();
    setState(() {
      _enrollments = refreshed;
      _certificates = refreshedCertificates;
    });
    await Future.wait([refreshed, refreshedCertificates]);
  }

  Future<void> _openCertificate(Map<String, dynamic> certificate) async {
    final number = certificate['certificateNumber']?.toString();
    if (number == null || number.isEmpty || certificate['status'] != 'issued') return;

    final uri = buildCertificatePageUri(
      apiUrl: apiBaseUrl,
      certificateNumber: number,
      pageUrl: certificatePageBaseUrl,
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من نشر certificate.html بجانب واجهة المنصة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من إعدادات المتصفح.')),
        );
      }
    }
  }

  Future<void> _requestCertificate(Map<String, dynamic> enrollment) async {
    final enrollmentId = enrollment['enrollmentId']?.toString();
    final academyId = enrollment['academyId']?.toString();
    final courseId = enrollment['courseId']?.toString();
    if (enrollmentId == null || academyId == null || courseId == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    setState(() => _certificateRequestingFor = enrollmentId);
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/certificate',
      ).replace(queryParameters: {'academyId': academyId, 'courseId': courseId});
      final response = await http.post(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'course_not_completed' => 'أكمل جميع الدروس المنشورة في الدورة أولاً.',
          'course_has_no_published_lessons' => 'لا توجد دروس منشورة مؤهلة لإصدار شهادة.',
          'course_has_no_published_levels' => 'لا توجد مستويات منشورة في هذه الدورة.',
          'published_level_unavailable' => 'تعذر التحقق من أحد مستويات الدورة المنشورة.',
          'certificate_revoked' => 'هذه الشهادة ملغاة. يرجى التواصل مع إدارة الأكاديمية.',
          _ => 'تعذر إصدار الشهادة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final certificate = Map<String, dynamic>.from(decoded);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.workspace_premium_outlined, size: 42),
          title: const Text('شهادة إتمام الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تم التحقق من إكمال جميع الدروس المنشورة.'),
              const SizedBox(height: 12),
              const Text('رقم الشهادة'),
              SelectableText(
                certificate['certificateNumber']?.toString() ?? '-',
                style: Theme.of(dialogContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('تاريخ الإصدار: ${_formatLearningActivity(certificate['issuedAt'].toString())}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (mounted) {
        try {
          await _refresh();
        } catch (_) {
          // Certificate issuance succeeded; a dashboard refresh can be retried separately.
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _certificateRequestingFor = null);
    }
  }

  Future<void> _requestCourseRecommendations() async {
    final goalController = TextEditingController();
    final interestsController = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتشف دورات تناسب هدفك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalController,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'ما الذي تريد تعلمه؟',
                hintText: 'مثال: تعلم تطوير تطبيقات الهاتف',
                helperText: 'لا تكتب اسمك أو بريدك أو أي معلومات شخصية.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: interestsController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'اهتمامات إضافية (اختياري)',
                hintText: 'برمجة، تصميم، قواعد بيانات',
              helperText: 'اكتب موضوعات تعليمية فقط، دون بيانات شخصية.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final goal = goalController.text.trim();
              if (goal.length >= 2) {
                Navigator.of(dialogContext).pop({
                  'goal': goal,
                  'interests': interestsController.text.trim(),
                });
              }
            },
            child: const Text('ابحث عن دورات'),
          ),
        ],
      ),
    );
    goalController.dispose();
    interestsController.dispose();
    if (request == null || !mounted) return;

    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    final interests = (request['interests'] ?? '')
        .split(RegExp(r'[,،;；]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value.length <= 100)
        .take(20)
        .toList();

    setState(() {
      _recommendationsLoading = true;
      _recommendationError = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/recommendations/courses'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({
          'goal': request['goal'],
          'interests': interests,
          'learnerLevel': 'unknown',
          'locale': 'ar',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        final message = switch (response.statusCode) {
          429 => 'وصلت إلى حد طلبات الاقتراح. حاول بعد دقيقة.',
          503 => 'خدمة الاقتراحات غير مفعّلة حالياً.',
          _ => 'تعذر الحصول على الاقتراحات (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['recommendations'] is! List) {
        throw const FormatException('صيغة اقتراحات الدورات غير صحيحة');
      }
      final recommendations = (decoded['recommendations'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _recommendations = recommendations;
          _recommendationsLoaded = true;
          _recommendationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recommendations = [];
          _recommendationsLoaded = false;
          _recommendationError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _recommendationsLoading = false);
    }
  }

  String _enrollmentStatusLabel(String? status) => switch (status) {
    'active' => 'نشطة',
    'completed' => 'مكتملة',
    'pending' => 'بانتظار الموافقة',
    'cancelled' => 'ملغاة',
    'expired' => 'منتهية',
    _ => status ?? 'غير محددة',
  };

  String _formatLearningActivity(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    final date = '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعلمي ودوراتي'),
            actions: [
              IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _enrollments,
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
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(snapshot.error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final items = [...(snapshot.data ?? const <Map<String, dynamic>>[])];
              items.sort((a, b) {
                final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(aDate ?? DateTime.fromMillisecondsSinceEpoch(0));
              });
              final completedCourses = items.where((item) => item['status'] == 'completed').length;
              final totalTracked = items.fold<int>(0, (sum, item) =>
                  sum + ((item['trackedLessons'] as num?)?.toInt() ?? 0));
              final totalCompleted = items.fold<int>(0, (sum, item) =>
                  sum + ((item['completedLessons'] as num?)?.toInt() ?? 0));
              final overallProgress = calculateWeightedLearningProgress(items);
              return RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length + (items.isEmpty ? 4 : 3),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ملخص رحلتك التعليمية',
                                  style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 20,
                                runSpacing: 12,
                                children: [
                                  _LearningMetric(label: 'الدورات', value: '${items.length}', icon: Icons.menu_book_outlined),
                                  _LearningMetric(label: 'دورات مكتملة', value: '${completedCourses}', icon: Icons.verified_outlined),
                                  _LearningMetric(label: 'الدروس المكتملة', value: '${totalCompleted} / ${totalTracked}', icon: Icons.task_alt_outlined),
                                  _LearningMetric(label: 'متوسط التقدم', value: '${overallProgress.toStringAsFixed(0)}%', icon: Icons.trending_up),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return FutureBuilder<List<Map<String, dynamic>>>(
                        future: _certificates,
                        builder: (context, certificateSnapshot) {
                          if (certificateSnapshot.hasError) {
                            return Card(child: ListTile(
                              leading: const Icon(Icons.workspace_premium_outlined),
                              title: const Text('شهاداتي'),
                              subtitle: Text(certificateSnapshot.error.toString()),
                              trailing: IconButton(
                                tooltip: 'إعادة تحميل الشهادات',
                                onPressed: () => setState(() => _certificates = _loadCertificates()),
                                icon: const Icon(Icons.refresh),
                              ),
                            ));
                          }
                          final certificates = certificateSnapshot.data ?? const [];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  if (certificateSnapshot.connectionState == ConnectionState.waiting)
                                    const LinearProgressIndicator()
                                  else if (certificates.isEmpty)
                                    const Text('ستظهر هنا شهادات الدورات التي أكملتها وأُصدرت لك.')
                                  else
                                    ...certificates.map((certificate) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(certificate['status'] == 'issued'
                                          ? Icons.verified_outlined : Icons.gpp_bad_outlined),
                                      title: SelectableText(certificate['certificateNumber']?.toString() ?? '-'),
                                      subtitle: Text('الدورة: ${_courseTitles['${certificate['academyId']}:${certificate['courseId']}'] ?? certificate['courseId']} • ${_formatLearningActivity(certificate['issuedAt']?.toString() ?? '')}'),
                                      trailing: certificate['status'] == 'issued'
                                          ? IconButton(
                                              tooltip: 'عرض الشهادة وطباعتها',
                                              onPressed: () => _openCertificate(certificate),
                                              icon: const Icon(Icons.open_in_new),
                                            )
                                          : const Text('ملغاة'),
                                    )),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    }
                    if (index == 2) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'اقتراحات تناسب أهدافك',
                                      style: Theme.of(context).textTheme.titleLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'طلب اقتراحات جديدة',
                                    onPressed: _recommendationsLoading
                                        ? null
                                        : _requestCourseRecommendations,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('اكتب هدفك التعليمي لنرتب لك الدورات المنشورة والمعتمدة الأقرب إليه.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _recommendationsLoading
                                    ? null
                                    : _requestCourseRecommendations,
                                icon: _recommendationsLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lightbulb_outline),
                                label: Text(_recommendationsLoading
                                    ? 'جارٍ البحث...'
                                    : 'اقترح لي دورات'),
                              ),
                              if (_recommendationError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _recommendationError!,
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                ),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const Divider(height: 24),
                                ..._recommendations.map((recommendation) {
                                  final academyId = recommendation['academyId']?.toString() ?? '';
                                  final courseId = recommendation['courseId']?.toString() ?? '';
                                  final title = _courseTitles['$academyId:$courseId'] ?? courseId;
                                  final score = (recommendation['score'] as num?)?.toInt() ?? 0;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                    title: Text(title),
                                    subtitle: Text(recommendation['rationale']?.toString() ?? ''),
                                    trailing: Text('$score%'),
                                    onTap: academyId.isEmpty || courseId.isEmpty
                                        ? null
                                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                              builder: (_) => CourseDetailPage(
                                                academyId: academyId,
                                                courseId: courseId,
                                              ),
                                            )),
                                  );
                                }),
                              ] else if (!_recommendationsLoading && _recommendationError == null) ...[
                                const SizedBox(height: 8),
                                Text(_recommendationsLoaded
                                    ? 'لا توجد دورات عامة منشورة ومعتمدة مناسبة في الفهرس حالياً.'
                                    : 'ستظهر الاقتراحات هنا بعد طلبها.'),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return const Card(child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لم تسجل في أي دورة بعد. تصفح الأكاديميات لاختيار دورتك الأولى.'),
                      ));
                    }
                    final item = items[index - 3];
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final completed = item['completedLessons'] ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _courseTitles['${item['academyId']}:${item['courseId']}']
                                  ?? item['courseId']?.toString()
                                  ?? 'دورة تعليمية',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('الأكاديمية: ${item['academyId'] ?? '-'}'),
                            Text('الحالة: ${_enrollmentStatusLabel(item['status']?.toString())}'),
                            if (item['lastActivityAt'] != null)
                              Text(
                                'آخر نشاط: ${_formatLearningActivity(item['lastActivityAt'].toString())}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0.0, 1.0),
                                      minHeight: 9,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text('${progress.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('الدروس المكتملة: $completed من $tracked درساً تم تتبعه'),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: canContinueEnrollment(item)
                                  ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                                        builder: (_) => CourseDetailPage(
                                          academyId: item['academyId'].toString(),
                                          courseId: item['courseId'].toString(),
                                        ),
                                      ))
                                  : null,
                              icon: const Icon(Icons.play_arrow),
                              label: Text(canContinueEnrollment(item)
                                  ? 'متابعة التعلم'
                                  : 'التعلم غير متاح لهذه الحالة'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: !canRequestEnrollmentCertificate(item)
                                  || _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? null
                                  : () => _requestCertificate(item),
                              icon: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.workspace_premium_outlined),
                              label: const Text('طلب شهادة الإتمام'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
}
),'');
    final courseId=id.isEmpty?'course_'+DateTime.now().microsecondsSinceEpoch.toString():id;
    final document={
      'schemaVersion':'1.0.0','documentType':'course','id':courseId,
      'slug':courseId.replaceAll('_','-'),
      'title':{'ar':title,'en':title},
      'description':{'ar':_courseDescription.text.trim(),'en':_courseDescription.text.trim()},
      'academic':{'stage':'professional','gradeOrYear':null,'subjectId':courseId,
        'specialtyId':null,'qualificationLevel':null,'jurisdiction':null},
      'delivery':{'mode':'self_paced','liveProvider':null},
      'status':'draft','visibility':'private','language':'ar',
      'supportedLanguages':['ar','en'],'levelRefs':[],'assessments':[],
      'instructorIds':[],'mediaPolicy':{'streamingOnly':true,'allowDownload':false,'watermark':true},
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
      'contentVersion':1,
    };
    await _request('POST','/api/v1/creator/courses',body:{'courseDocument':document},accepted:{201});
    _courseTitle.clear();_courseDescription.clear();
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _loadLevels(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/levels');
    if(mounted)setState(()=>_levels=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _createLevel()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_levelTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId='level_'+DateTime.now().microsecondsSinceEpoch.toString();
    final document={
      'schemaVersion':'1.0.0','documentType':'level','id':levelId,'courseId':courseId,
      'title':{'ar':title,'en':title},
      'description':{'ar':'','en':''},
      'units':[{'id':'unit_01','title':{'ar':'الوحدة الأولى','en':'Unit 1'},'order':0,'lessons':[]}],
      'assessments':[],'liveSessions':[],
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
    };
    await _request('POST','/api/v1/creator/courses/$courseId/levels',body:{'levelDocument':document},accepted:{201});
    _levelTitle.clear();await _loadLevels(courseId);
  });
  Future<void> _createLesson()=>_perform(() async {
    final courseId=_selectedCourseId, levelId=_selectedLevelId;
    if(courseId==null||levelId==null)throw Exception('اختر دورة ومستوى أولاً.');
    final selected=_levels.firstWhere((level)=>level['id'].toString()==levelId);
    final expectedVersion=(selected['version'] as num?)?.toInt()??1;
    final document=Map<String,dynamic>.from(jsonDecode(jsonEncode(selected)) as Map);
    final units=(document['units'] as List? ?? []);
    if(units.isEmpty)throw Exception('أضف وحدة إلى المستوى أولاً.');
    final unit=Map<String,dynamic>.from(units.first as Map);
    final lessons=(unit['lessons'] as List? ?? []).toList();
    final title=_lessonTitle.text.trim(), body=_lessonBody.text.trim();
    if(title.length<2||body.isEmpty)throw Exception('أدخل عنوان الدرس ومحتواه.');
    lessons.add({
      'id':'lesson_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'order':lessons.length*1000,
      'status':'draft','contentVersion':1,
      'content':{'blocks':[{'type':'text','text':{'ar':body,'en':body}}]},
    });
    unit['lessons']=lessons;
    units[0]=unit;
    document['units']=units;
    await _request('PUT','/api/v1/creator/courses/$courseId/levels/$levelId',
      body:{'expectedVersion':expectedVersion,'levelDocument':document},accepted:{200});
    _lessonTitle.clear();_lessonBody.clear();await _loadLevels(courseId);
  });
  Future<void> _submitCourse(Map<String,dynamic> course)=>_perform(() async {
    await _request('POST','/api/v1/creator/courses/'+course['id'].toString()+'/submit',body:{},accepted:{200});
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _linkChannel()=>_perform(() async {
    await _request('POST','/api/v1/creator/channels/youtube',body:{
      'externalChannelId':_channelId.text.trim(),'channelTitle':_channelTitle.text.trim(),
      'channelUrl':_channelUrl.text.trim()},accepted:{201});
    _channelId.clear();_channelTitle.clear();_channelUrl.clear();
    final r=await _request('GET','/api/v1/creator/channels');
    if(mounted)setState(()=>_channels=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _createPlaylist()=>_perform(() async {
    final created=await _request('POST','/api/v1/creator/playlists',body:{
      'title':_playlistTitle.text.trim(),'description':_playlistDescription.text.trim(),
      'sourceUrl':_playlistUrl.text.trim()},accepted:{201});
    _playlistTitle.clear();_playlistDescription.clear();_playlistUrl.clear();
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState((){
      _playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      _selectedPlaylistId=created['id']?.toString();_playlistItems=[];
    });
  });
  Future<void> _loadItems(String id) async {
    final r=await _request('GET','/api/v1/creator/playlists/$id/items');
    if(mounted)setState(()=>_playlistItems=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _addVideo()=>_perform(() async {
    final id=_selectedPlaylistId;if(id==null)return;
    await _request('POST','/api/v1/creator/playlists/$id/items',body:{
      'videoUrl':_videoUrl.text.trim(),'title':_videoTitle.text.trim(),
      'description':_videoDescription.text.trim()},accepted:{201});
    _videoUrl.clear();_videoTitle.clear();_videoDescription.clear();await _loadItems(id);
  });
  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final id=_selectedPlaylistId;
    if(id==null)return;
    final target=index+delta;
    if(target<0||target>=_playlistItems.length)return;
    final reordered=List<Map<String,dynamic>>.from(_playlistItems);
    final moved=reordered.removeAt(index);
    reordered.insert(target,moved);
    await _request('PUT','/api/v1/creator/playlists/$id/items/order',body:{
      'itemIds':reordered.map((item)=>item['id'].toString()).toList()
    },accepted:{204});
    await _loadItems(id);
  });
  Future<void> _submit(Map<String,dynamic> p)=>_perform(() async {
    await _request('POST','/api/v1/creator/playlists/'+p['id'].toString()+'/submit',body:{},accepted:{200});
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState(()=>_playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Widget _field(TextEditingController c,String label,{String? hint})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,decoration:InputDecoration(labelText:label,hintText:hint,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مساحة المدرس وصانع المحتوى'),
        actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(_workspace==null)...[
          const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
          _field(_educatorName,'الاسم الذي سيظهر للطلاب'),
          _field(_educatorBio,'نبذة تعريفية'),
          FilledButton.icon(onPressed:_busy?null:_saveEducatorProfile,
            icon:const Icon(Icons.person_add_alt_1),label:const Text('حفظ الملف التعريفي')),
          const Divider(height:28),
          const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
          const SizedBox(height:12),_field(_slug,'اسم الرابط العام',hint:'instructor-name'),
          FilledButton.icon(onPressed:_busy?null:_createWorkspace,
            icon:const Icon(Icons.add_business_outlined),label:const Text('إنشاء مساحة المدرس')),
        ]else...[
          Card(child:ListTile(leading:const Icon(Icons.storefront_outlined),
            title:Text(_workspace!['publicSlug']?.toString()??'مساحة صانع المحتوى'),
            subtitle:Text('الحالة: '+(_workspace!['status']?.toString()??'—')))),
          const SizedBox(height:16),
          Text('قنوات YouTube المرتبطة',style:Theme.of(context).textTheme.titleLarge),
          if(_channels.isEmpty)const Text('لم تربط قناة بعد.'),
          for(final ch in _channels)Card(child:ListTile(
            leading:const Icon(Icons.smart_display_outlined),
            title:Text(ch['channelTitle']?.toString()??'قناة YouTube'),
            subtitle:Text(ch['channelUrl']?.toString()??''))),
          _field(_channelTitle,'اسم القناة'),_field(_channelId,'معرّف القناة على YouTube'),
          _field(_channelUrl,'رابط القناة',hint:'https://www.youtube.com/@yourchannel'),
          FilledButton.icon(onPressed:_busy?null:_linkChannel,
            icon:const Icon(Icons.link),label:const Text('ربط قناة YouTube')),
          const Divider(height:32),
          Text('قوائم الدروس التعليمية',style:Theme.of(context).textTheme.titleLarge),
          _field(_playlistTitle,'عنوان قائمة الدروس'),_field(_playlistDescription,'وصف القائمة'),
          _field(_playlistUrl,'رابط قائمة YouTube',hint:'https://www.youtube.com/playlist?list=...'),
          FilledButton.icon(onPressed:_busy?null:_createPlaylist,
            icon:const Icon(Icons.playlist_add),label:const Text('إضافة قائمة دروس')),
          if(_playlists.isEmpty)const Text('لم تضف أي قائمة بعد.'),
          for(final p in _playlists)Card(child:ListTile(
            selected:p['id']?.toString()==_selectedPlaylistId,
            leading:const Icon(Icons.video_library_outlined),
            title:Text(p['title']?.toString()??'قائمة تعليمية'),
            subtitle:Text((p['status']?.toString()??'draft')+' • '+(p['verificationStatus']?.toString()??'unverified')),
            onTap:_busy?null:()async{setState(()=>_selectedPlaylistId=p['id'].toString());await _loadItems(p['id'].toString());},
            trailing:p['status']=='draft'?IconButton(tooltip:'إرسال للمراجعة',
              onPressed:_busy?null:()=>_submit(p),icon:const Icon(Icons.send_outlined)):const Icon(Icons.lock_outline))),
          if(_selectedPlaylistId!=null)...[
            const Divider(height:32),
            Text('محتوى القائمة المختارة',style:Theme.of(context).textTheme.titleLarge),
            if(_playlistItems.isEmpty)const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
            for(var index=0;index<_playlistItems.length;index++)
              ListTile(
                leading:const Icon(Icons.play_circle_outline),
                title:Text(_playlistItems[index]['title']?.toString()??'درس فيديو'),
                subtitle:Text(_playlistItems[index]['canonicalUrl']?.toString()??''),
                trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[
                  IconButton(tooltip:'تحريك لأعلى',onPressed:_busy||index==0?null:()=>_moveItem(index,-1),icon:const Icon(Icons.arrow_upward)),
                  IconButton(tooltip:'تحريك لأسفل',onPressed:_busy||index==_playlistItems.length-1?null:()=>_moveItem(index,1),icon:const Icon(Icons.arrow_downward)),
                ]),
                onTap:(){final uri=Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString()??'');if(uri!=null)launchUrl(uri,mode:LaunchMode.externalApplication);}),
            _field(_videoTitle,'عنوان الفيديو'),_field(_videoUrl,'رابط فيديو YouTube'),
            _field(_videoDescription,'وصف الفيديو'),
            FilledButton.icon(onPressed:_busy?null:_addVideo,
              icon:const Icon(Icons.add_link),label:const Text('إضافة فيديو إلى القائمة')),
          ],
        ],
      ]),
    ));
}

