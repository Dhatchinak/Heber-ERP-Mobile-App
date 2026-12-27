import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:bhc_erp/core/auth/auth_provider.dart';
import 'package:bhc_erp/core/auth/user_type.dart';
import 'package:bhc_erp/login/screens/unified_login_screen.dart';
import 'package:bhc_erp/Staff/widgets/impersonation_banner.dart';
import 'package:bhc_erp/Staff/screens/staff_dashboard.dart';
import 'admin_dashboard.dart';
import 'hod_role_dashboard.dart';

/// Central destination for *every* login route, including OTP and remote view.
/// It reacts to role changes and logout without stale Navigator routes.
class RoleBasedHome extends StatelessWidget {
  const RoleBasedHome({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.isAuthenticated || !auth.userType.isStaffLike) {
      return const UnifiedLoginScreen();
    }
    final Widget page;
    switch (auth.userType) {
      case UserType.admin: page = const AdminDashboard(); break;
      case UserType.hod: page = const HodRoleDashboard(); break;
      default: page = const StaffDashboard(); break;
    }
    return ImpersonationBanner(child: page);
  }
}
