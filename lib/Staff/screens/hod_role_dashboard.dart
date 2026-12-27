import 'package:flutter/material.dart';
import 'role_console.dart';

/// Uses live department records rather than the legacy HOD mock data.
class HodRoleDashboard extends StatelessWidget {
  const HodRoleDashboard({super.key});
  @override
  Widget build(BuildContext context) => const RoleConsole(admin: false);
}
