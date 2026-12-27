import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:bhc_erp/core/utils/api_constants.dart';

/// Read-only mobile counterpart of the Staff ERP web services.
/// Write operations must be authorised by the backend, not this client.
class StaffRoleApi {
  static const _timeout = Duration(seconds: 18);

  static Future<dynamic> _get(String path, String token) async {
    final response = await http.get(
      Uri.parse('${ApiConstants.baseUrl}$path'),
      headers: ApiConstants.authHeaders(token),
    ).timeout(_timeout);
    if (response.statusCode == 401) {
      throw StateError('Session expired. Please sign in again.');
    }
    if (response.statusCode == 403) {
      throw StateError('Your account is not permitted to access this resource.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Unable to load ERP data (HTTP ${response.statusCode}).');
    }
    return jsonDecode(response.body);
  }

  static Future<List<Map<String, dynamic>>> staffDirectory(String token) async {
    final data = await _get('/staff', token);
    final items = data is List ? data :
        (data is Map ? (data['data'] as List? ?? []) : []);
    return items.whereType<Map>().map((item) =>
      Map<String, dynamic>.from(item)).toList(growable: false);
  }

  static Future<Map<String, dynamic>> adminStats(String token) async {
    final result = await _get('/admin/dashboard/stats', token);
    if (result is! Map) throw StateError('Invalid dashboard response.');
    return Map<String, dynamic>.from(result);
  }

  static Future<List<Map<String, dynamic>>> routeSettings(String token) async {
    final result = await _get('/route', token);
    final items = result is List ? result : <dynamic>[];
    return items.whereType<Map>().map((item) =>
      Map<String, dynamic>.from(item)).toList(growable: false);
  }

  static Future<List<Map<String, dynamic>>> sidebar(String token) async {
    final result = await _get('/sidebar', token);
    final items = result is List ? result : <dynamic>[];
    return items.whereType<Map>().map((item) =>
      Map<String, dynamic>.from(item)).toList(growable: false);
  }
}
