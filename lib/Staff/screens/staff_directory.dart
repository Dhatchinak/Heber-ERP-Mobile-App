import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:bhc_erp/core/auth/auth_provider.dart';
import 'package:bhc_erp/Staff/services/staff_role_api.dart';
import 'role_home.dart';

class StaffDirectory extends StatefulWidget {
  final bool departmentOnly;
  const StaffDirectory({super.key, this.departmentOnly = false});

  @override
  State<StaffDirectory> createState() => _StaffDirectoryState();
}

class _StaffDirectoryState extends State<StaffDirectory> {
  late Future<List<Map<String, dynamic>>> _staff;
  String _search = '';
  String _stream = 'All';
  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final auth = context.read<AuthProvider>();
    _staff = StaffRoleApi.staffDirectory(auth.accessToken ?? '');
  }

  List<Map<String, dynamic>> _scoped(
      List<Map<String, dynamic>> list, AuthProvider auth) {
    if (widget.departmentOnly) {
      final dept = (auth.userData?['department_code'] ?? '').toString().trim().toLowerCase();
      if (dept.isEmpty) return [];
      list = list.where((s) => (s['department_code'] ?? '')
          .toString().trim().toLowerCase() == dept).toList();
    }
    if (_stream != 'All') {
      list = list.where((s) => (s['stream'] ?? '').toString() == _stream).toList();
    }
    final q = _search.toLowerCase().trim();
    if (q.isNotEmpty) {
      list = list.where((s) =>
          '${s['name'] ?? ''} ${s['staff_id'] ?? ''} ${s['designation'] ?? ''}'
          .toLowerCase().contains(q)).toList();
    }
    list.sort((a, b) => (a['name'] ?? '').toString()
        .compareTo((b['name'] ?? '').toString()));
    return list;
  }

  Future<void> _remote(Map<String, dynamic> staff) async {
    final auth = context.read<AuthProvider>();
    if (widget.departmentOnly || !auth.canRemoteView || auth.isImpersonating) return;
    final id = staff['staff_id']?.toString() ?? '';
    final name = staff['name']?.toString() ?? id;
    final allowed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start Remote View?'),
        content: Text('Open the staff account of $name ($id)? All actions will use the borrowed staff permissions and the server will record this session.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
        ],
      ),
    );
    if (allowed != true || !mounted) return;
    try {
      await auth.impersonateStaff(id);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const RoleBasedHome()), (_) => false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final permitted = widget.departmentOnly ? auth.hasRole('hod') || auth.hasRole('admin')
        : auth.hasRole('admin');
    if (!auth.isAuthenticated || !permitted) {
      return const Scaffold(body: Center(child: Text('Access denied for this account.')));
    }
    final color = widget.departmentOnly ? const Color(0xFF156A68) : const Color(0xFF3648B8);
    return Scaffold(
      appBar: AppBar(title: Text(widget.departmentOnly ? 'Department faculty' : 'Staff directory'),
        actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => setState(_reload))]),
      body: Column(children: [
        Container(
          padding: const EdgeInsets.all(18),
          color: color.withValues(alpha: 0.08),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.departmentOnly
                ? '${auth.userData?['department_name'] ?? 'My department'} · ${auth.userData?['department_code'] ?? ''}'
                : 'Staff records from Heber ERP',
                style: TextStyle(color: color, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextField(onChanged: (v) => setState(() => _search = v),
              decoration: InputDecoration(hintText: 'Search name, ID or designation',
                prefixIcon: const Icon(Icons.search), filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
          ]),
        ),
        Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(future: _staff,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Padding(padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.wifi_off_outlined, size: 40),
                  const SizedBox(height: 12),
                  Text('Unable to load faculty: ${snapshot.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => setState(_reload), child: const Text('Retry')),
                ])));
            }
            final full = snapshot.data ?? [];
            final streams = <String>{'All', ...full.map((s) => (s['stream'] ?? '').toString())};
            final records = _scoped(full, auth);
            return Column(children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  Text('${records.length} faculty', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  DropdownButton<String>(value: streams.contains(_stream) ? _stream : 'All',
                    items: streams.where((v) => v.isNotEmpty).map((s) => DropdownMenuItem(value: s,
                      child: Text(s))).toList(),
                    onChanged: (s) => setState(() => _stream = s ?? 'All')),
                ])),
              Expanded(child: records.isEmpty
                ? const Center(child: Text('No matching faculty in this scope.'))
                : ListView.separated(itemCount: records.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final s = records[index];
                      final name = (s['name'] ?? 'Unnamed staff').toString();
                      final staffId = (s['staff_id'] ?? '').toString();
                      return ListTile(
                        leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.1),
                            child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                                style: TextStyle(color: color, fontWeight: FontWeight.bold))),
                        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('$staffId · ${s['designation'] ?? 'Faculty'}\n${s['department_name'] ?? ''}',
                            maxLines: 2), isThreeLine: true,
                        trailing: !widget.departmentOnly && auth.canRemoteView && !auth.isImpersonating
                            ? IconButton(icon: const Icon(Icons.open_in_new), tooltip: 'Remote View',
                                onPressed: () => _remote(s)) : null,
                      );
                    })),
            ]);
          }))
      ]),
    );
  }
}
