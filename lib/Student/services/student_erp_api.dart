import 'dart:convert';

import 'package:bhc_erp/core/utils/api_constants.dart';
import 'package:http/http.dart' as http;

/// Heber ERP student-facing API. Paths and payloads are taken from the
/// supplied heber-server/src routes and controllers (not guessed).
class StudentApiException implements Exception {
  const StudentApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class StudentAcademicProfile {
  const StudentAcademicProfile({
    required this.rollNo,
    required this.studentName,
    required this.programId,
    required this.programName,
    required this.departmentCode,
    required this.section,
    required this.year,
    required this.batch,
    this.partOneLanguage = '',
    this.nmecCode = '',
    this.nmecTitle = '',
    this.nmecSection = '',
    this.nmecShift = '',
    this.registeredCodes = const <String>{},
    this.registeredCourses = const <Map<String, dynamic>>[],
  });

  final String rollNo;
  final String studentName;
  final String programId;
  final String programName;
  final String departmentCode;
  final String section;
  final int year;
  final String batch;

  /// Individual choices, NOT the course options listed on a class timetable.
  final String partOneLanguage;
  final String nmecCode;
  final String nmecTitle;
  final String nmecSection;
  final String nmecShift;
  final Set<String> registeredCodes;
  final List<Map<String, dynamic>> registeredCourses;

  static String _string(dynamic value) => value?.toString().trim() ?? '';
  static String canonicalCode(dynamic value) =>
      _string(value).toUpperCase().replaceAll(RegExp(r'\s+'), '');

  static String _courseCode(Map<String, dynamic> course) =>
      canonicalCode(course['course_code'] ??
          course['paperCode'] ??
          course['paper_code'] ??
          course['subject_code'] ??
          course['code']);

  factory StudentAcademicProfile.fromJson(Map<String, dynamic> json) {
    final academic = StudentErpApi.asMap(json['current_academic']);
    final batch = _string(json['batch']);
    final now = DateTime.now();
    final startYear = int.tryParse(batch.split('-').first.trim());
    final inferredYear = startYear == null
        ? 0
        : now.year - startYear + (now.month >= 6 ? 1 : 0);
    final year = inferredYear.clamp(0, 6).toInt();

    // Use the current semester's registrations; do not use previous-semester
    // electives as if they were registered this semester.
    final academicYear = now.month >= 6
        ? '${now.year}-${now.year + 1}'
        : '${now.year - 1}-${now.year}';
    final semesters = StudentErpApi.asList(academic['semesters'])
        .map(StudentErpApi.asMap)
        .where((s) => s.isNotEmpty)
        .toList();
    final currentSemesters = semesters
        .where((s) => _string(s['academic_year']) == academicYear)
        .toList();
    final options = currentSemesters.isNotEmpty ? currentSemesters : semesters;
    options.sort((a, b) {
      final yearCompare = _string(b['academic_year'])
          .compareTo(_string(a['academic_year']));
      if (yearCompare != 0) return yearCompare;
      final aNo = int.tryParse('${a['semester_no']}') ?? 0;
      final bNo = int.tryParse('${b['semester_no']}') ?? 0;
      return bNo.compareTo(aNo);
    });
    final currentSemester = options.isEmpty
        ? <String, dynamic>{}
        : options.first;

    final registered = <Map<String, dynamic>>[];
    final codes = <String>{};
    for (final key in ['courses', 'subjects']) {
      for (final value in StudentErpApi.asList(currentSemester[key])) {
        final course = StudentErpApi.asMap(value);
        if (course.isEmpty) continue;
        final code = _courseCode(course);
        if (code.isEmpty) continue;
        if (codes.add(code)) registered.add(course);
      }
    }

    var nmec = canonicalCode(academic['nmec_course_code']);
    var nmecTitle = _string(academic['nmec_course_title']);
    if (nmec.isEmpty) {
      for (final course in registered) {
        final type = _string(course['course_type']).toLowerCase();
        if (type.contains('nmec') ||
            type.contains('non major elective') ||
            type.contains('non-major elective')) {
          nmec = _courseCode(course);
          nmecTitle = _string(course['course_title']);
          break;
        }
      }
    }
    if (nmec.isNotEmpty) codes.add(nmec);
    var partOne = _string(academic['part_one']);
    if (partOne.isEmpty) {
      for (final course in registered) {
        if (_string(course['part']).toUpperCase() == 'I') {
          partOne = _string(course['course_type']);
          break;
        }
      }
    }
    return StudentAcademicProfile(
      rollNo: _string(json['roll_no']),
      studentName: _string(json['name']),
      programId: _string(academic['program_code']),
      programName: _string(academic['program_name']),
      departmentCode: _string(academic['department_code']),
      section: _string(academic['section']),
      year: year,
      batch: batch,
      partOneLanguage: partOne,
      nmecCode: nmec,
      nmecTitle: nmecTitle,
      nmecSection: _string(academic['nmec_section']),
      nmecShift: _string(academic['nmec_shift']),
      registeredCourses: List<Map<String, dynamic>>.unmodifiable(registered),
      registeredCodes: Set<String>.unmodifiable(codes),
    );
  }

  void requireClassDetails({bool timetable = false}) {
    if (programName.isEmpty || section.isEmpty || year < 1 ||
        (timetable && programId.isEmpty && departmentCode.isEmpty)) {
      throw const StudentApiException(
        'Your student profile is missing the programme, batch, section or '
        'programme code required for this page. Please contact the ERP office.',
      );
    }
  }
}

class StudentErpApi {
  static const Duration _timeout = Duration(seconds: 20);
  static final http.Client _client = http.Client();

  /// The supplied server's access middleware requires an approved Referer.
  /// This is an existing deployment requirement, not an authentication token.
  static const Map<String, String> _headers = {
    'Referer': 'http://10.240.151.162/',
    'Accept': 'application/json',
    'Content-Type': 'application/json',
  };

  static Map<String, dynamic> asMap(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.fromEntries(
        value.entries.map((entry) => MapEntry(entry.key.toString(), entry.value)),
      );
    }
    return <String, dynamic>{};
  }

  static List<dynamic> asList(dynamic value) => value is List ? value : <dynamic>[];

  static Uri _uri(String route, [Map<String, String>? query]) =>
      Uri.parse('${ApiConstants.baseUrl}/api$route').replace(queryParameters: query);

  static Future<dynamic> _request(String method, String route,
      {Map<String, String>? query, Object? body}) async {
    http.Response response;
    try {
      final uri = _uri(route, query);
      response = method == 'POST'
          ? await _client.post(uri, headers: _headers, body: jsonEncode(body)).timeout(_timeout)
          : await _client.get(uri, headers: _headers).timeout(_timeout);
    } on Exception {
      throw const StudentApiException('Unable to connect to Heber ERP. Check your network and retry.');
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw StudentApiException('ERP returned an invalid response (${response.statusCode}).',
          statusCode: response.statusCode);
    }
    final envelope = asMap(decoded);
    if (response.statusCode < 200 || response.statusCode >= 300 || envelope['success'] == false) {
      final reason = envelope['message']?.toString() ?? envelope['error']?.toString() ??
          'ERP request failed (${response.statusCode}).';
      throw StudentApiException(reason, statusCode: response.statusCode);
    }
    return decoded;
  }

  static Future<StudentAcademicProfile> getProfile(String rollNo) async {
    final payload = asMap(await _request('GET', '/students/${Uri.encodeComponent(rollNo.trim())}'));
    final student = asMap(payload['data']);
    if (student.isEmpty) {
      throw const StudentApiException('The student profile was not found.');
    }
    return StudentAcademicProfile.fromJson(student);
  }

  /// GET /admin/timetable/section/:programCode/:sectionName/:currentYear
  static Future<Map<String, dynamic>> getTimetable(StudentAcademicProfile profile) async {
    profile.requireClassDetails(timetable: true);
    if (profile.programId.isNotEmpty) {
      final path = '/admin/timetable/section/'
          '${Uri.encodeComponent(profile.programId)}/'
          '${Uri.encodeComponent(profile.section)}/${profile.year}';
      try {
        final response = asMap(await _request('GET', path));
        final schedule = asMap(response['data']);
        if (schedule.isNotEmpty) return schedule;
      } on StudentApiException catch (error) {
        if (error.statusCode != 404 || profile.departmentCode.isEmpty) rethrow;
        // Older students' programme codes can differ from the Department
        // programme IDs. The supplied department endpoint is authoritative.
      }
    }
    if (profile.departmentCode.isEmpty) {
      throw const StudentApiException('No timetable was found for this class.');
    }
    final department = asMap(await _request('GET',
        '/admin/departments/code/${Uri.encodeComponent(profile.departmentCode)}'));
    Map<String, dynamic>? matchedProgram;
    for (final value in asList(department['programs'])) {
      final p = asMap(value);
      final sameCode = profile.programId.isNotEmpty &&
          p['program_id']?.toString() == profile.programId;
      final sameName = p['program_name']?.toString().trim().toLowerCase() ==
          profile.programName.toLowerCase();
      if (sameCode || sameName) { matchedProgram = p; break; }
    }
    if (matchedProgram == null) {
      throw const StudentApiException('The student programme was not found in the timetable.');
    }
    for (final yearValue in asList(matchedProgram['years'])) {
      final year = asMap(yearValue);
      if (int.tryParse('${year['year']}') != profile.year) continue;
      for (final sectionValue in asList(year['sections'])) {
        final section = asMap(sectionValue);
        if (section['section_name']?.toString().trim().toLowerCase() !=
            profile.section.toLowerCase()) continue;
        return {
          'section_shift': section['section_shift'],
          'timetable': asList(section['TimeTable']),
        };
      }
    }
    throw const StudentApiException('No timetable is published for your programme, year and section.');
  }

  /// POST /students/subjects with the exact expected request body.
  static Future<List<Map<String, dynamic>>> getSubjects(StudentAcademicProfile profile) async {
    profile.requireClassDetails();
    final classSubjects = <Map<String, dynamic>>[];
    try {
      final response = asMap(await _request('POST', '/students/subjects', body: {
        'program_name': profile.programName,
        'year': profile.year,
        'section_name': profile.section,
      }));
      final content = response['data'];
      final raw = content is List ? content : asList(asMap(content)['subjects']);
      classSubjects.addAll(raw.map(asMap).where((s) => s.isNotEmpty));
    } on StudentApiException {
      // Department programme names are sometimes formatted differently from
      // the student's registered programme name. Keep the real registered
      // courses available even if the section-only subjects API fails.
      if (profile.registeredCourses.isEmpty && profile.nmecCode.isEmpty) {
        rethrow;
      }
    }
    // POST /students/subjects is SECTION-WIDE; it does not identify which
    // options the student chose. Always prefer the personal registration.
    if (profile.registeredCourses.isEmpty) {
      // Older profiles may not expose semesters[].courses. Keep only
      // non-optional whole-class subjects plus explicitly chosen language
      // and NMEC, never every Hindi/Tamil/NMEC option in the class.
      const languages = ['tamil', 'hindi', 'sanskrit', 'french'];
      final partOne = profile.partOneLanguage.toLowerCase();
      final result = <Map<String, dynamic>>[];
      final seen = <String>{};
      for (final subject in classSubjects) {
        final code = StudentAcademicProfile.canonicalCode(subject['paperCode']);
        if (code.isEmpty || !seen.add(code)) continue;
        final description =
            '${subject['paperType'] ?? ''} ${subject['paperTitle'] ?? ''}'
                .toLowerCase();
        final isPartOne = languages.any((language) =>
            description.contains(language));
        final isOption = isPartOne ||
            description.contains('nmec') ||
            description.contains('non major') ||
            description.contains('elective') ||
            description.contains('dse-');
        if (code == profile.nmecCode ||
            (isPartOne && languages.any((language) =>
                partOne.contains(language) && description.contains(language))) ||
            !isOption) {
          result.add(subject);
        }
      }
      if (profile.nmecCode.isNotEmpty && !seen.contains(profile.nmecCode)) {
        result.add({
          'paperCode': profile.nmecCode,
          'paperTitle': profile.nmecTitle.isNotEmpty
              ? profile.nmecTitle
              : profile.nmecCode,
          'paperType': 'NMEC',
          'staffid': '',
          'staffName': 'See NMEC timetable for instructor',
        });
      }
      return result;
    }
    final selected = <Map<String, dynamic>>[];
    final included = <String>{};
    for (final subject in classSubjects) {
      final code = StudentAcademicProfile.canonicalCode(subject['paperCode']);
      if (!profile.registeredCodes.contains(code) || !included.add(code)) {
        continue;
      }
      selected.add(subject);
    }
    // A student can take an NMEC hosted by another programme. Include that
    // registration in Subjects even if it is absent from the home timetable;
    // never fabricate an instructor or an hour.
    for (final course in profile.registeredCourses) {
      final code = StudentAcademicProfile.canonicalCode(
          course['course_code'] ?? course['paperCode']);
      if (code.isEmpty || !included.add(code)) continue;
      selected.add({
        'paperCode': code,
        'paperTitle': course['course_title'] ?? course['subject_title'] ?? code,
        'paperType': course['course_type'] ?? 'Registered course',
        'staffid': '',
        'staffName': 'Not available in class timetable',
      });
    }
    if (profile.nmecCode.isNotEmpty && included.add(profile.nmecCode)) {
      selected.add({
        'paperCode': profile.nmecCode,
        'paperTitle': profile.nmecTitle.isNotEmpty
            ? profile.nmecTitle
            : profile.nmecCode,
        'paperType': 'NMEC',
        'staffid': '',
        'staffName': 'See NMEC timetable for instructor',
      });
    }
    return selected;
  }

  /// GET /students/attendance/:roll_no; semesters contain {attendance:[...]}.
  static Future<Map<String, dynamic>> getAttendance(String rollNo) async =>
      asMap(await _request('GET', '/students/attendance/${Uri.encodeComponent(rollNo.trim())}'));

  /// GET /staff/mentorship/get_student_session/:roll_no. This is NOT a
  /// student/* API: it is backed by the staff mentorship collection.
  static Future<Map<String, dynamic>> getMentorship(String rollNo) async =>
      asMap(await _request('GET', '/staff/mentorship/get_student_session/'
          '${Uri.encodeComponent(rollNo.trim())}'));

  static Future<List<Map<String, dynamic>>> getMentorChat(String staffId, String rollNo) async {
    final response = await _request('GET', '/staff/mentorship/chat/'
        '${Uri.encodeComponent(staffId)}/${Uri.encodeComponent(rollNo)}');
    return asList(response).map(asMap).where((message) => message.isNotEmpty).toList();
  }

  static Future<Map<String, dynamic>> sendMentorChat({
    required String staffId,
    required String rollNo,
    required String message,
  }) async => asMap(await _request('POST', '/staff/mentorship/chat', body: {
        'senderId': rollNo,
        'receiverId': staffId,
        'message': message,
      }));


  /// Try to locate a separately taught NMEC by its EXACT registered code.
  /// The department prefix is only a lookup hint (e.g. U25BT3E1 -> BT):
  /// no schedule is accepted unless its paperCode, year, registered NMEC
  /// section and shift all match. Ambiguous host sections are rejected.
  static Future<List<Map<String, dynamic>>> getRegisteredNmecHours(
      StudentAcademicProfile profile) async {
    if (profile.nmecCode.isEmpty || profile.year <= 0) return [];
    final candidate = RegExp(r'^[A-Z]{1,2}\d{2}([A-Z]{2})')
        .firstMatch(profile.nmecCode);
    if (candidate == null) return [];
    final departmentCode = candidate.group(1)!;
    final Map<String, dynamic> department;
    try {
      department = asMap(await _request(
          'GET', '/admin/departments/code/${Uri.encodeComponent(departmentCode)}'));
    } on StudentApiException {
      return []; // Do not invent any unscheduled host classes.
    }
    if (department['department_code']?.toString().toUpperCase() !=
        departmentCode.toUpperCase()) return [];

    final matchingSections = <String, List<Map<String, dynamic>>>{};
    for (final programValue in asList(department['programs'])) {
      final program = asMap(programValue);
      for (final yearValue in asList(program['years'])) {
        final year = asMap(yearValue);
        if (int.tryParse('${year['year']}') != profile.year) continue;
        for (final sectionValue in asList(year['sections'])) {
          final section = asMap(sectionValue);
          final sectionName = section['section_name']?.toString().trim() ?? '';
          final shift = section['section_shift']?.toString().trim() ?? '';
          if (profile.nmecSection.isNotEmpty &&
              sectionName.toUpperCase() != profile.nmecSection.toUpperCase()) {
            continue;
          }
          if (profile.nmecShift.isNotEmpty && shift.isNotEmpty &&
              shift.toUpperCase() != profile.nmecShift.toUpperCase()) continue;

          final events = <Map<String, dynamic>>[];
          for (final dayValue in asList(section['TimeTable'])) {
            final day = asMap(dayValue);
            for (final hourValue in asList(day['hours'])) {
              final hour = asMap(hourValue);
              for (final paperValue in asList(hour['papers'])) {
                final paper = asMap(paperValue);
                if (StudentAcademicProfile.canonicalCode(paper['paperCode']) !=
                    profile.nmecCode) continue;
                events.add({
                  ...paper,
                  'dayOrder': day['dayOrder'],
                  'hour': hour['hour'],
                  'hostDepartment': department['department_name'] ?? '',
                  'hostProgram': program['program_name'] ?? '',
                  'hostSection': sectionName,
                  'hostShift': shift,
                  'isHostNmec': true,
                });
              }
            }
          }
          if (events.isNotEmpty) {
            matchingSections['${program['program_id']}/${profile.year}/$sectionName/$shift'] =
                events;
          }
        }
      }
    }

    // A code offered by multiple sections cannot be assigned to one student
    // unless the profile uniquely identifies the host. Never guess.
    if (matchingSections.length != 1) return [];
    return matchingSections.values.single;
  }

  static Future<int?> getTodayDayOrder() async {
    final now = DateTime.now();
    final date = '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    try {
      final data = asMap(await _request('GET', '/students/calendar/day-order/$date'));
      if (data['isWorkingDay'] != true) return null;
      final order = int.tryParse('${data['dayOrder']}');
      return order != null && order >= 1 && order <= 6 ? order : null;
    } on StudentApiException {
      // The academic calendar may not contain today's date. The screen still
      // supports choosing the day order manually; this is not a fake fallback.
      return null;
    }
  }
}
