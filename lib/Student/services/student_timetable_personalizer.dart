import 'student_erp_api.dart';

/// Builds a *student* timetable out of a section timetable. A section may
/// contain every Tamil/Hindi/Sanskrit/French or NMEC option simultaneously.
/// Enrollment is determined only from GET /students/:roll_no.
class StudentTimetablePersonalizer {
  static String _str(dynamic value) => value?.toString().trim() ?? '';

  static String _code(Map<String, dynamic> paper) =>
      StudentAcademicProfile.canonicalCode(
          paper['paperCode'] ?? paper['course_code'] ?? paper['paper_code']);

  static String _languageName(String value) {
    final s = value.toLowerCase();
    for (final name in [
      'tamil', 'hindi', 'sanskrit', 'french', 'malayalam',
      'telugu', 'arabic', 'urdu', 'german',
    ]) {
      if (s.contains(name)) return name;
    }
    return '';
  }

  static bool _partOneOption(Map<String, dynamic> paper) {
    final category = '${_str(paper['paperType'])} '
            '${_str(paper['language_type'])} '
            '${_str(paper['paperTitle'])}'
        .toLowerCase();
    // English/Part-II is common and must NOT be treated as Part-I.
    if (category.contains('english') && !category.contains('french')) {
      return false;
    }
    return _languageName(category).isNotEmpty;
  }

  static bool _choicePaper(Map<String, dynamic> paper) {
    final text = '${_str(paper['paperType'])} '
            '${_str(paper['language_type'])}'
        .toLowerCase();
    return _partOneOption(paper) ||
        text.contains('nmec') ||
        text.contains('non-major') ||
        text.contains('non major') ||
        text.contains('elective') ||
        text.contains('dse-') ||
        text.contains('dse ') ||
        text.startsWith('dse');
  }

  static bool isRegistered(
    StudentAcademicProfile profile,
    Map<String, dynamic> paper,
  ) {
    final code = _code(paper);
    if (_partOneOption(paper)) {
      final selected = _languageName(profile.partOneLanguage);
      final offered = _languageName(
          '${_str(paper['paperType'])} ${_str(paper['paperTitle'])}');
      // When the explicit Part-I selection is present, it wins over an
      // inconsistent/old semesters[].courses code.
      if (selected.isNotEmpty) return selected == offered;
    }
    final paperType = _str(paper['paperType']).toLowerCase();
    if (profile.nmecCode.isNotEmpty &&
        (paperType.contains('nmec') ||
         paperType.contains('non-major') ||
         paperType.contains('non major'))) {
      return code == profile.nmecCode;
    }
    if (code.isNotEmpty && profile.registeredCodes.contains(code)) return true;

    // A paper code is the enrollment identity. Never match an NMEC/DSE
    // just because the course title or the student's section is the same.
    if (_choicePaper(paper)) return false;

    // Old or partially populated student records might not contain any
    // semester courses; then retain only ordinary whole-class periods.
    return profile.registeredCourses.isEmpty;
  }

  static List<Map<String, dynamic>> selectPapers(
    StudentAcademicProfile profile,
    List<dynamic> papers,
  ) {
    final selected = <Map<String, dynamic>>[];
    for (final value in papers) {
      final paper = StudentErpApi.asMap(value);
      if (paper.isEmpty) continue;
      final code = _code(paper);
      if (code.isEmpty && _str(paper['paperTitle']).isEmpty) continue;
      if (isRegistered(profile, paper)) selected.add(paper);
    }
    return selected;
  }

  static Map<String, dynamic> personalize(
    StudentAcademicProfile profile,
    Map<String, dynamic> sectionTimetable, {
    List<Map<String, dynamic>> externalNmec = const [],
  }) {
    final outputDays = <Map<String, dynamic>>[];
    for (final d in StudentErpApi.asList(sectionTimetable['timetable'])) {
      final day = StudentErpApi.asMap(d);
      final outputHours = <Map<String, dynamic>>[];
      for (final h in StudentErpApi.asList(day['hours'])) {
        final hour = StudentErpApi.asMap(h);
        outputHours.add({
          ...hour,
          'papers': selectPapers(profile, StudentErpApi.asList(hour['papers'])),
        });
      }
      outputDays.add({...day, 'hours': outputHours});
    }

    // Only external NMEC entries that the student explicitly enrolled for
    // can be merged. Never merge a host department's whole timetable.
    for (final event in externalNmec) {
      if (profile.nmecCode.isEmpty ||
          StudentAcademicProfile.canonicalCode(event['paperCode']) !=
              profile.nmecCode) continue;
      final order = int.tryParse('${event['dayOrder']}');
      final period = int.tryParse('${event['hour']}');
      if (order == null || period == null) continue;

      var day = outputDays.cast<Map<String, dynamic>>().firstWhere(
        (d) => int.tryParse('${d['dayOrder']}') == order,
        orElse: () => <String, dynamic>{},
      );
      if (day.isEmpty) {
        day = {'dayOrder': order, 'hours': <Map<String, dynamic>>[]};
        outputDays.add(day);
      }
      final hours = StudentErpApi.asList(day['hours']);
      var hour = hours.map(StudentErpApi.asMap).firstWhere(
        (h) => int.tryParse('${h['hour']}') == period,
        orElse: () => <String, dynamic>{},
      );
      if (hour.isEmpty) {
        hour = {'hour': period, 'isScheduled': true, 'papers': <dynamic>[]};
        hours.add(hour);
      }
      final papers = StudentErpApi.asList(hour['papers']);
      if (!papers.map(StudentErpApi.asMap).any((p) => _code(p) == profile.nmecCode)) {
        papers.add({...event, 'isHostNmec': true});
      }
      hour['papers'] = papers;
      day['hours'] = hours;
    }

    outputDays.sort((a, b) =>
        (int.tryParse('${a['dayOrder']}') ?? 0)
            .compareTo(int.tryParse('${b['dayOrder']}') ?? 0));
    return {...sectionTimetable, 'timetable': outputDays};
  }

  static bool containsSelectedNmec(
      StudentAcademicProfile profile, Map<String, dynamic> timetable) {
    if (profile.nmecCode.isEmpty) return true;
    for (final d in StudentErpApi.asList(timetable['timetable'])) {
      final day = StudentErpApi.asMap(d);
      for (final h in StudentErpApi.asList(day['hours'])) {
        final hour = StudentErpApi.asMap(h);
        for (final p in StudentErpApi.asList(hour['papers'])) {
          if (_code(StudentErpApi.asMap(p)) == profile.nmecCode) return true;
        }
      }
    }
    return false;
  }
}
