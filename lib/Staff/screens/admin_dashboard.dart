import 'package:flutter/material.dart';
import 'role_console.dart';

/// Admin-only landing. Live metrics and supported functions are in RoleConsole.
class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key});
  @override
  Widget build(BuildContext context) => const RoleConsole(admin: true);
}
