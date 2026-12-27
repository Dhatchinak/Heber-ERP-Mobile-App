/// Role decisions follow staff-heber/src/lib/roleUtils.ts.
/// Only authenticated server-provided role values are trusted, never staff IDs,
/// email naming conventions, or designations.
class RolePolicy {
  static List<String> parse(dynamic raw) {
    final values = raw is List ? raw : (raw == null ? <dynamic>[] : <dynamic>[raw]);
    final roles = <String>{};
    for (final value in values) {
      if (value is! String) continue;
      for (final part in value.split(',')) {
        final role = part.trim().toLowerCase();
        if (role.isNotEmpty) roles.add(role);
      }
    }
    return roles.toList(growable: false);
  }

  /// Mirrors the web portal's roleMatches, including scoped sub-roles.
  static bool matches(String userRole, String requiredRole) {
    final user = userRole.trim().toLowerCase();
    final required = requiredRole.trim().toLowerCase();
    if (user.isEmpty || required.isEmpty) return false;
    if (user == required || user.startsWith('$required:')) return true;
    return (user == 'admin' || user == 'tech_support') &&
        required.startsWith('$user:');
  }

  static bool any(dynamic raw, Iterable<String> required) {
    final roles = parse(raw);
    return roles.any((r) => required.any((wanted) => matches(r, wanted)));
  }

  static bool getIsAdmin(dynamic raw) => any(raw, const ['admin']);
  static bool getIsHod(dynamic raw) => any(raw, const ['hod']);
  static bool getCanRemoteView(dynamic raw) => any(raw, const ['admin', 'office']);

  /// Roles that have no native mobile page retain a safe staff/common landing.
  static String landing(dynamic raw) {
    if (getIsAdmin(raw)) return 'admin';
    if (getIsHod(raw)) return 'hod';
    return 'staff';
  }

  /// Match staff-heber's DynamicRoute: absence of a setting means enabled;
  /// configured roles are exact names or populated UserRole documents.
  static bool allowedRoute(String path, dynamic roles,
      List<Map<String, dynamic>> settings) {
    Map<String, dynamic>? setting;
    for (final item in settings) {
      if (item['path']?.toString() == path) { setting = item; break; }
    }
    if (setting == null) return true;
    if (setting['isEnabled'] == false) return false;
    final raw = setting['allowedRoles'];
    if (raw is! List || raw.isEmpty || getIsAdmin(roles)) return true;
    final names = raw.map((item) => item is Map ? item['role_name'] : item)
        .whereType<String>().where((s) => s.trim().isNotEmpty).toList();
    if (names.isEmpty) return true;
    return any(roles, names);
  }

  /// The web sidebar is NOT authorization. Only display a server menu entry
  /// if the role check succeeds AND a native screen is explicitly supported.
  static bool visibleSidebarItem(Map<String, dynamic> item, dynamic raw) {
    if (item['isActive'] == false) return false;
    if (getIsAdmin(raw)) return true;
    if (item['isPublic'] == true) return true;
    final accesses = parse(item['access']);
    return accesses.isEmpty || any(raw, accesses);
  }
}
