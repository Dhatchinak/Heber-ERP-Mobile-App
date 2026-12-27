import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:bhc_erp/core/auth/auth_provider.dart';
import 'package:bhc_erp/core/auth/user_type.dart';
import 'package:bhc_erp/core/auth/role_policy.dart';
import 'package:bhc_erp/Staff/services/staff_role_api.dart';
import 'package:bhc_erp/Staff/common/MentoringFormActivity%20.dart';
import 'package:bhc_erp/Staff/common/StaffBioAttendance.dart';
import 'package:bhc_erp/Staff/common/TimeTable.dart';
import 'package:bhc_erp/Staff/common/class_attendance.dart';
import 'package:bhc_erp/Staff/common/profile.dart';
import 'package:bhc_erp/Staff/common/publications.dart';
import 'package:bhc_erp/Staff/common/hall_booking/hall_booking_screen.dart';
import 'staff_dashboard.dart';

class RoleModule {
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final List<String> requiredRoles;
  const RoleModule(this.id, this.title, this.description, this.icon,
      {this.requiredRoles = const ['staff', 'hod', 'admin']});
}

class StaffRoleModules {
  static const common = <RoleModule>[
    RoleModule('staff-home', 'Staff workspace', 'Courses, classes and personal overview', Icons.space_dashboard_outlined),
    RoleModule('timetable', 'My timetable', 'Assigned papers and teaching hours', Icons.calendar_month_outlined),
    RoleModule('class-attendance', 'Class attendance', 'Mark attendance for assigned classes', Icons.fact_check_outlined),
    RoleModule('mentoring', 'Student mentorship', 'Mentor sessions and mentees', Icons.diversity_3_outlined),
    RoleModule('bio-attendance', 'Biometric attendance', 'My recorded attendance', Icons.fingerprint),
    RoleModule('profile', 'My profile', 'College staff profile', Icons.badge_outlined),
    RoleModule('publications', 'Publications', 'Academic research activities', Icons.menu_book_outlined),
    RoleModule('hall-booking', 'Hall booking', 'Reserve campus halls', Icons.meeting_room_outlined),
  ];

  static const portalRoutes = <String, String>{
    'staff-home': '/staff-dashboard',
    'timetable': '/timetable/staff',
    'class-attendance': '/attendance',
    'mentoring': '/mentor_staff/dashboard',
    'bio-attendance': '/bioattendance',
    'profile': '/profile',
    'publications': '/academic/publication',
    'hall-booking': '/office/hallbooking/bookhall',
  };

  static Future<void> open(BuildContext context, String id) async {
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated || !auth.userType.isStaffLike) return;
    final module = common.where((item) => item.id == id).toList();
    if (module.isEmpty || !RolePolicy.any(auth.staffRoles, module.first.requiredRoles)) return;
    final path = portalRoutes[id];
    if (path == null) return;
    try {
      final settings = await StaffRoleApi.routeSettings(auth.accessToken ?? '');
      if (!RolePolicy.allowedRoute(path, auth.staffRoles, settings)) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('This module is disabled for your role.')));
        }
        return;
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to validate ERP module access: $error')));
      }
      return;
    }
    if (!context.mounted || !auth.isAuthenticated) return;
    final staffId = auth.userData?['staff_id']?.toString() ?? '';
    Widget? destination;
    switch (id) {
      case 'staff-home': destination = const StaffDashboard(); break;
      case 'timetable': destination = const StaffTimetableScreen(); break;
      case 'class-attendance':
        if (staffId.isEmpty) return;
        destination = ProfessionalClassAttendanceScreen(
          staffId: staffId,
          baseApiUrl: 'https://apierp.bhc.edu.in',
          refererUrl: 'http://117.232.64.75',
        );
        break;
      case 'mentoring': destination = const UnifiedMentoringDashboard(); break;
      case 'bio-attendance': destination = const StaffBioAttendanceScreen(); break;
      case 'profile': destination = const StaffProfileScreen(); break;
      case 'publications': destination = const EnhancedPublicationsScreen(); break;
      case 'hall-booking': destination = const HallBookingScreen(); break;
    }
    if (destination != null) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => destination!));
    }
  }
}
