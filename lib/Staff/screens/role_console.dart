import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:bhc_erp/core/auth/auth_provider.dart';
import 'package:bhc_erp/core/auth/role_policy.dart';
import 'package:bhc_erp/Staff/services/staff_role_api.dart';
import 'role_modules.dart';
import 'staff_directory.dart';
import 'staff_master_screen.dart';

class RoleConsole extends StatefulWidget {
  final bool admin;
  const RoleConsole({super.key, required this.admin});

  @override
  State<RoleConsole> createState() => _RoleConsoleState();
}

class _RoleConsoleState extends State<RoleConsole> {
  late Future<Map<String, dynamic>> _summary;
  late Future<List<Map<String, dynamic>>> _routes;
  late Future<List<Map<String, dynamic>>> _menu;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final auth = context.read<AuthProvider>();
    _routes = StaffRoleApi.routeSettings(auth.accessToken ?? '');
    _menu = StaffRoleApi.sidebar(auth.accessToken ?? '');
    if (widget.admin) {
      _summary = StaffRoleApi.adminStats(auth.accessToken ?? '');
    } else {
      _summary = _loadHodSummary(auth);
    }
  }

  Future<Map<String, dynamic>> _loadHodSummary(AuthProvider auth) async {
    final departmentCode = (auth.userData?['department_code'] ?? '').toString().toLowerCase();
    if (departmentCode.isEmpty) throw StateError('The staff account does not have a department code.');
    final list = await StaffRoleApi.staffDirectory(auth.accessToken ?? '');
    final own = list.where((s) =>
        (s['department_code'] ?? '').toString().trim().toLowerCase() == departmentCode).toList();
    return {'facultyCount': own.length};
  }

  void _open(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Widget _summaryView() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _summary,
      builder: (_, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(height: 106, child: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              const Icon(Icons.wifi_off_outlined, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(child: Text('Live totals unavailable. ${snapshot.error}', style: const TextStyle(fontSize: 12))),
              TextButton(onPressed: () => setState(_load), child: const Text('Retry')),
            ]));
        }
        final summary = snapshot.data ?? {};
        if (!widget.admin) {
          return _MetricRow(metrics: [
            _Metric('Department faculty', '${summary['facultyCount'] ?? '–'}', Icons.groups_2_outlined),
          ]);
        }
        final data = summary['data'];
        final stats = data is Map ? data : summary;
        final students = stats['students'] is Map ? stats['students'] as Map : {};
        final staff = stats['staff'] is Map ? stats['staff'] as Map : {};
        final programs = stats['programs'] is Map ? stats['programs'] as Map : {};
        return _MetricRow(metrics: [
          _Metric('Students', '${students['total'] ?? '–'}', Icons.school_outlined),
          _Metric('Staff', '${staff['total'] ?? '–'}', Icons.badge_outlined),
          _Metric('Programs', '${programs['totalPrograms'] ?? '–'}', Icons.auto_stories_outlined),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final permitted = widget.admin ? auth.hasRole('admin') : auth.hasRole('hod');
    if (!auth.isAuthenticated || !permitted) {
      return const Scaffold(body: Center(child: Text('This role cannot open the requested dashboard.')));
    }
    final heading = widget.admin ? 'Administration' : 'Department leadership';
    final color = widget.admin ? const Color(0xFF3447A8) : const Color(0xFF14776B);
    final name = (auth.userData?['name'] ?? 'Faculty').toString();
    final department = (auth.userData?['department_name'] ?? 'Bishop Heber College').toString();
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      appBar: AppBar(title: const Text('HEBER · STAFF ERP'),
        backgroundColor: Colors.white,
        actions: [IconButton(
          icon: Icon(auth.isImpersonating ? Icons.keyboard_return_outlined : Icons.logout_outlined),
          tooltip: auth.isImpersonating ? 'Return to Admin' : 'Sign out',
          onPressed: () => auth.isImpersonating ? auth.endImpersonation() : auth.logout())]),
      body: RefreshIndicator(onRefresh: () async {
        setState(_load);
        try { await _summary; } catch (_) {}
      }, child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [color, const Color(0xFF151F45)]),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: color.withValues(alpha: .19), blurRadius: 20, offset: const Offset(0, 8))]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.verified_user_outlined, color: Colors.white70, size: 20),
              const SizedBox(width: 8),
              Text(widget.admin ? 'ADMIN ACCESS' : 'HOD ACCESS',
                style: const TextStyle(color: Colors.white70, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 16),
            Text(heading, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
            const SizedBox(height: 5),
            Text(name, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
            Text(department, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: auth.staffRoles.map((role) =>
              Chip(label: Text(role.toUpperCase(), style: const TextStyle(fontSize: 10, color: Colors.white)),
                backgroundColor: Colors.white.withValues(alpha: .18), side: BorderSide.none,
                visualDensity: VisualDensity.compact)).toList()),
          ]),
        ),
        const SizedBox(height: 24),
        _heading('Live overview'),
        const SizedBox(height: 12),
        _summaryView(),
        const SizedBox(height: 22),
        _heading(widget.admin ? 'Administrative tools' : 'Department tools'),
        const SizedBox(height: 12),
        if (widget.admin && !auth.isImpersonating) ...[
          _ActionTile(icon: Icons.supervisor_account_outlined, color: color,
            title: 'Staff Master · Remote View',
            description: 'Open another staff account using the authorised remote session',
            onTap: () => _open(context, const StaffMasterScreen())),
          _ActionTile(icon: Icons.manage_accounts_outlined, color: color,
            title: 'All staff directory',
            description: 'Search college staff and open eligible remote sessions',
            onTap: () => _open(context, const StaffDirectory())),
        ] else ...[
          _ActionTile(icon: Icons.groups_2_outlined, color: color,
            title: 'My department faculty',
            description: 'Department-scoped staff and designation list',
            onTap: () => _open(context, const StaffDirectory(departmentOnly: true))),
          _ActionTile(icon: Icons.info_outline_rounded, color: color,
            title: 'My HOD scope',
            description: 'Scope: ${auth.userData?['hod_for'] ?? 'Not specified'} · Department: ${auth.userData?['department_code'] ?? 'N/A'}',
            onTap: () => _open(context, const StaffDirectory(departmentOnly: true))),
        ],
        const SizedBox(height: 18),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _menu,
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox.shrink();
            final flattened = <Map<String, dynamic>>[];
            for (final item in snapshot.data!) {
              if (RolePolicy.visibleSidebarItem(item, auth.staffRoles)) {
                flattened.add(item);
                final children = item['items'];
                if (children is List) {
                  for (final child in children) {
                    if (child is Map) {
                      final mapped = Map<String, dynamic>.from(child);
                      if (RolePolicy.visibleSidebarItem(mapped, auth.staffRoles)) {
                        flattened.add(mapped);
                      }
                    }
                  }
                }
              }
            }
            final shortcuts = <RoleModule>[];
            for (final item in flattened) {
              final href = item['href']?.toString();
              for (final module in StaffRoleModules.common) {
                if (StaffRoleModules.portalRoutes[module.id] == href &&
                    !shortcuts.any((m) => m.id == module.id) &&
                    RolePolicy.any(auth.staffRoles, module.requiredRoles)) {
                  shortcuts.add(module);
                }
              }
            }
            if (shortcuts.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _heading('ERP menu shortcuts'),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 7, children: shortcuts.map((module) =>
                ActionChip(avatar: Icon(module.icon, size: 17),
                  label: Text(module.title, style: const TextStyle(fontSize: 12)),
                  onPressed: () => StaffRoleModules.open(context, module.id))).toList()),
              const SizedBox(height: 10),
            ]);
          },
        ),
        const SizedBox(height: 22),
        _heading('My staff workspace'),
        const SizedBox(height: 6),
        const Padding(padding: EdgeInsets.only(bottom: 12), child: Text(
          'Your existing teaching features stay available with your staff login.',
          style: TextStyle(fontSize: 12, color: Color(0xFF62708A)))),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _routes,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()));
            }
            if (snapshot.hasError) {
              return const Padding(padding: EdgeInsets.all(14),
                child: Text('Unable to verify module permissions. Refresh to retry.',
                  style: TextStyle(color: Colors.deepOrange)));
            }
            final settings = snapshot.data ?? [];
            final available = StaffRoleModules.common.where((module) =>
              RolePolicy.any(auth.staffRoles, module.requiredRoles) &&
              RolePolicy.allowedRoute(StaffRoleModules.portalRoutes[module.id] ?? '',
                auth.staffRoles, settings)).toList();
            if (available.isEmpty) return const Text('No enabled staff modules for this role.');
            return Column(children: available.map((module) =>
              _ActionTile(icon: module.icon, color: color,
                title: module.title, description: module.description,
                onTap: () => StaffRoleModules.open(context, module.id))).toList());
          },
        ),
        const SizedBox(height: 24),
        const Text('Modules not yet built for mobile are deliberately not displayed. Web portal permissions remain authoritative.',
          style: TextStyle(fontSize: 11, color: Color(0xFF75849C))),
      ])),
    );
  }

  Widget _heading(String text) => Text(text,
      style: const TextStyle(fontSize: 17, color: Color(0xFF1C2C4E), fontWeight: FontWeight.w800));
}

class _Metric { final String label; final String value; final IconData icon;
  const _Metric(this.label, this.value, this.icon); }

class _MetricRow extends StatelessWidget {
  final List<_Metric> metrics;
  const _MetricRow({required this.metrics});
  @override
  Widget build(BuildContext context) => Row(children: metrics.map((metric) =>
    Expanded(child: Container(
      margin: const EdgeInsets.only(right: 7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EAF3))),
      child: Column(children: [
        Icon(metric.icon, color: const Color(0xFF4A5BB5), size: 22),
        const SizedBox(height: 9),
        Text(metric.value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(metric.label, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
          textAlign: TextAlign.center, maxLines: 2),
      ])))).toList());
}

class _ActionTile extends StatelessWidget {
  final IconData icon; final Color color; final String title;
  final String description; final VoidCallback onTap;
  const _ActionTile({required this.icon, required this.color, required this.title,
    required this.description, required this.onTap});
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 10),
    child: Material(color: Colors.white, borderRadius: BorderRadius.circular(16),
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(16),
        child: Container(padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE9EDF5)),
            borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Container(width: 44, height: 44, decoration: BoxDecoration(
              color: color.withValues(alpha: .09), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: color)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 4),
                Text(description, style: const TextStyle(color: Color(0xFF68768E), fontSize: 11),
                  maxLines: 2, overflow: TextOverflow.ellipsis)])),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF8490A5)),
          ])))));
}
