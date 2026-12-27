import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'user_type.dart';
import 'role_policy.dart';
import '../utils/api_constants.dart';

// UserRole alias kept for backward compatibility with existing Staff screens
enum UserRole { staff, hod, admin }

// Keys stored in SharedPreferences — only these are touched on logout
class _PrefKeys {
  static const accessToken  = 'auth_access_token';
  static const userData     = 'auth_user_data';
  static const userType     = 'auth_user_type';
  static const rollNo       = 'auth_roll_no';
  static const studentName  = 'auth_student_name';
  static const studentDob   = 'auth_student_dob';
}

class AuthProvider extends ChangeNotifier {
  bool _isAuthenticated = false;
  bool _isLoading       = false;
  String? _accessToken;
  Map<String, dynamic>? _userData;
  UserType _userType = UserType.unknown;

  // Student fields
  String? _studentRollNo;
  String? _studentName;
  String? _studentDob;

  // ── Getters ──────────────────────────────────────────────────────────────
  List<String> get staffRoles => RolePolicy.parse(_userData?['role']);
  bool hasRole(String role) => RolePolicy.any(_userData?['role'], [role]);
  bool get canRemoteView => RolePolicy.getCanRemoteView(_userData?['role']);
  bool get isAuthenticated => _isAuthenticated;
  bool get isLoading       => _isLoading;
  String? get accessToken  => _accessToken;
  Map<String, dynamic>? get userData => _userData;
  UserType get userType    => _userType;
  String? get studentRollNo => _studentRollNo;
  String? get studentName   => _studentName;
  String? get studentDob    => _studentDob;

  /// Convenience getter used by Staff screens
  UserRole get userRole {
    switch (_userType) {
      case UserType.hod:   return UserRole.hod;
      case UserType.admin: return UserRole.admin;
      default:             return UserRole.staff;
    }
  }

  // ── Init ─────────────────────────────────────────────────────────────────
  Future<void> init() async {
    _isLoading = true;
    notifyListeners();
    await _loadSavedAuth();
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _loadSavedAuth() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedToken    = prefs.getString(_PrefKeys.accessToken);
      final savedUserData = prefs.getString(_PrefKeys.userData);
      final savedType     = prefs.getString(_PrefKeys.userType);

      _studentRollNo = prefs.getString(_PrefKeys.rollNo);
      _studentName   = prefs.getString(_PrefKeys.studentName);
      _studentDob    = prefs.getString(_PrefKeys.studentDob);
      _userType      = UserTypeExtension.fromString(savedType ?? 'unknown');

      if (savedToken != null && savedToken.isNotEmpty && savedUserData != null) {
        try {
          _accessToken     = savedToken;
          _userData        = json.decode(savedUserData) as Map<String, dynamic>;
          _isAuthenticated = true;
          // Verify server-side revocation and refresh roles on restore.
          // Do not keep a revoked or expired staff token active offline.
          await _validateSavedStaffSession();
        } catch (e) {
          debugPrint('AuthProvider: failed to parse saved session — $e');
          await _clearAuthPrefs();
        }
      } else if (_studentRollNo != null && _studentRollNo!.isNotEmpty) {
        _isAuthenticated = true;
      }
    } catch (e) {
      debugPrint('AuthProvider: init error — $e');
    }
  }


  Future<void> _validateSavedStaffSession() async {
    if (_accessToken == null || _userData == null) return;
    try {
      final status = await http.get(
        Uri.parse('${ApiConstants.staffBase}/staff/auth/session-status'),
        headers: ApiConstants.authHeaders(_accessToken!),
      ).timeout(const Duration(seconds: 9));
      if (status.statusCode == 401 || status.statusCode == 403) {
        await _clearAuthPrefs();
        _accessToken = null;
        _userData = null;
        _userType = UserType.unknown;
        _isAuthenticated = false;
        return;
      }
      if (status.statusCode != 200) return; // transient server issue
      final id = _userData?['staff_id']?.toString() ?? '';
      if (id.isEmpty) return;
      final response = await http.get(
        Uri.parse('${ApiConstants.staffBase}/staff/${Uri.encodeComponent(id)}'),
        headers: ApiConstants.authHeaders(_accessToken!),
      ).timeout(const Duration(seconds: 9));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map && data['staff_id']?.toString() == id) {
          _userData = {...?_userData, 'role': data['role'],
            'hod_for': data['hod_for'],
            'department_code': data['department_code'],
            'department_name': data['department_name'],
            'stream': data['stream'], 'shift': data['shift']};
          _userType = _detectUserType(_userData!, '');
          await _persistStaffSession(
            token: _accessToken!, userData: _userData!, userType: _userType);
        }
      }
    } catch (_) {
      // A temporary connection failure must not manufacture extra permissions;
      // it retains only the previously authenticated server-provided roles.
    }
  }

  // Staff login uses the server's OTP flow. There is no DOB-based
  // staff-login endpoint in the supplied server implementation.
  Future<void> loginWithStaffIdAndDOB(String staffId, String dob) async {
    throw UnsupportedError('Staff DOB login is not supported. Sign in with a staff OTP.');
  }

  // ── Staff OTP login ───────────────────────────────────────────────────────
  Future<void> loginWithOTP(Map<String, dynamic> userData) async {
    final staffId = userData['staff_id']?.toString() ?? '';
    if (staffId.isEmpty) throw Exception('Invalid staff data.');

    final email = userData['college_email']?.toString() ??
        userData['email']?.toString() ?? '';
    final type  = _detectUserType(userData, email);

    // Token should come from the server OTP verification response.
    // If it's already in userData (from verify-otp response), use it.
    final token = userData['token']?.toString() ??
        userData['access_token']?.toString() ?? '';
    if (token.isEmpty) throw Exception('No token in OTP response.');

    final fullData = {
      'login_method': 'otp',
      'login_time': DateTime.now().toIso8601String(),
      ...userData,
    };

    await _persistStaffSession(token: token, userData: fullData, userType: type);
    _accessToken     = token;
    _userData        = fullData;
    _userType        = type;
    _isAuthenticated = true;
    notifyListeners();
  }

  // ── saveStaffSession (called by OTPLoginScreen) ───────────────────────────
  Future<void> saveStaffSession({
    required String accessToken,
    required String refreshToken, // stored for future use
    required Map<String, dynamic> userData,
  }) async {
    final email = userData['college_email']?.toString() ??
        userData['email']?.toString() ?? '';
    final type  = _detectUserType(userData, email);

    await _persistStaffSession(token: accessToken, userData: userData, userType: type);
    _accessToken     = accessToken;
    _userData        = userData;
    _userType        = type;
    _isAuthenticated = true;
    notifyListeners();
  }

  // ── Student session ───────────────────────────────────────────────────────
  // Call this ONLY after server-side DOB verification has succeeded.
  Future<void> saveStudentSession({
    required String rollNo,
    required String name,
    required String dob,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_PrefKeys.accessToken);
    await prefs.remove(_PrefKeys.userData);
    _accessToken = null;
    _userData = null;
    _isImpersonating = false;
    _adminSnapshotToken = null;
    _adminSnapshotUserData = null;
    await prefs.setString(_PrefKeys.userType,     UserType.student.stringValue);
    await prefs.setString(_PrefKeys.rollNo,       rollNo);
    await prefs.setString(_PrefKeys.studentName,  name);
    await prefs.setString(_PrefKeys.studentDob,   dob);

    _studentRollNo   = rollNo;
    _studentName     = name;
    _studentDob      = dob;
    _userType        = UserType.student;
    _isAuthenticated = true;
    notifyListeners();
  }

  // ── Admin: Staff Master (remote-view / impersonation) ───────────────────────
  bool _isImpersonating = false;
  String? _adminSnapshotToken;
  Map<String, dynamic>? _adminSnapshotUserData;

  bool get isImpersonating => _isImpersonating;

  /// Admin enters a staff ID -> POST /staff/remote-view -> borrow that staff's
  /// session (token + profile) exactly like the web portal's "Remote View".
  Future<void> impersonateStaff(String targetStaffId) async {
    if (!_isAuthenticated || !canRemoteView || _isImpersonating ||
        _accessToken == null) {
      throw StateError('Remote View requires an active authorised admin session.');
    }
    final targetId = targetStaffId.trim().toUpperCase();
    if (!RegExp(r'^BHC-[A-Z]{3}-\d{5}$').hasMatch(targetId)) {
      throw ArgumentError('Enter a valid staff ID (BHC-XXX-XXXXX).');
    }
    final response = await http.post(
      Uri.parse(ApiConstants.staffRemoteView),
      headers: ApiConstants.authHeaders(_accessToken!),
      body: json.encode({'target_staff_id': targetId}),
    ).timeout(const Duration(seconds: 15));
    final decoded = json.decode(response.body);
    if (decoded is! Map || response.statusCode != 200 ||
        decoded['success'] != true || decoded['token'] is! String ||
        decoded['data'] is! Map) {
      throw StateError(decoded is Map
          ? (decoded['message']?.toString() ?? 'Remote View denied.')
          : 'Remote View denied.');
    }
    final target = Map<String, dynamic>.from(decoded['data'] as Map);
    if (target['staff_id']?.toString().toUpperCase() != targetId) {
      throw StateError('Remote View returned a different staff member.');
    }
    _adminSnapshotToken = _accessToken;
    _adminSnapshotUserData = Map<String, dynamic>.from(_userData ?? {});
    _accessToken = decoded['token'] as String;
    _userData = target;
    _userType = _detectUserType(target, '');
    _isImpersonating = true;
    // SECURITY: The borrowed staff token is deliberately NEVER persisted.
    // Restarting the app restores the original admin session, not a borrowed one.
    notifyListeners();
  }

  Future<void> endImpersonation() async {
    if (!_isImpersonating) return;
    _accessToken = _adminSnapshotToken;
    _userData = _adminSnapshotUserData;
    _userType = _detectUserType(_userData ?? {}, '');
    _adminSnapshotToken = null;
    _adminSnapshotUserData = null;
    _isImpersonating = false;
    notifyListeners();
  }

  // ── Logout ────────────────────────────────────────────────────────────────
  Future<void> logout() async {
    await _clearAuthPrefs(); // only removes auth keys, not all prefs
    _isImpersonating = false;
    _adminSnapshotToken = null;
    _adminSnapshotUserData = null;
    _isAuthenticated = false;
    _accessToken     = null;
    _userData        = null;
    _userType        = UserType.unknown;
    _studentRollNo   = null;
    _studentName     = null;
    _studentDob      = null;
    notifyListeners();
  }

  void setLoading(bool v) {
    _isLoading = v;
    notifyListeners();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────
  UserType _detectUserType(Map<String, dynamic> data, String email) {
    final roles = data['role'];
    if (RolePolicy.getIsAdmin(roles)) return UserType.admin;
    if (RolePolicy.getIsHod(roles)) return UserType.hod;
    return UserType.staff;
  }

  String? _parseError(String body) {
    try {
      final decoded = json.decode(body) as Map<String, dynamic>;
      return decoded['message']?.toString() ??
             decoded['error']?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistStaffSession({
    required String token,
    required Map<String, dynamic> userData,
    required UserType userType,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_PrefKeys.rollNo);
    await prefs.remove(_PrefKeys.studentName);
    await prefs.remove(_PrefKeys.studentDob);
    _studentRollNo = null;
    _studentName = null;
    _studentDob = null;
    await prefs.setString(_PrefKeys.accessToken, token);
    await prefs.setString(_PrefKeys.userData,    json.encode(userData));
    await prefs.setString(_PrefKeys.userType,    userType.stringValue);
  }

  /// Removes only authentication-related keys — never wipes all prefs.
  Future<void> _clearAuthPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_PrefKeys.accessToken);
    await prefs.remove(_PrefKeys.userData);
    await prefs.remove(_PrefKeys.userType);
    await prefs.remove(_PrefKeys.rollNo);
    await prefs.remove(_PrefKeys.studentName);
    await prefs.remove(_PrefKeys.studentDob);
  }
}
