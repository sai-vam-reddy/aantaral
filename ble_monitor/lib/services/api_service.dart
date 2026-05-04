import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import 'local_db_service.dart';

class ApiService {
  // Local Database instance
  static final LocalDbService _localDb = LocalDbService();

  // ── AUTH (MOCKED FOR LOCAL STORAGE) ───────────────────────────────

  static Future<Map<String, dynamic>> login(String username, String password) async {
    // Mock login since we are using local storage
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', 'local_token');
    await prefs.setString('refresh_token', 'local_refresh');
    await prefs.setString('user_role', 'admin');
    await prefs.setString('username', username);
    await prefs.setInt('user_id', 1);
    
    return {'success': true, 'data': {'username': username, 'role': 'admin'}};
  }

  static Future<Map<String, dynamic>> register(Map<String, dynamic> userData) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', 'local_token');
    await prefs.setString('refresh_token', 'local_refresh');
    await prefs.setString('user_role', userData['role'] ?? 'user');
    await prefs.setString('username', userData['username'] ?? 'User');
    await prefs.setInt('user_id', 1);
    
    return {'success': true, 'data': userData};
  }

  static Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  }

  static Future<UserModel?> getProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString('username') ?? 'Admin';
    final role = prefs.getString('user_role') ?? 'admin';
    
    return UserModel(
      id: 1, 
      username: username, 
      email: '$username@local.dev', 
      firstName: username, 
      lastName: '', 
      role: role
    );
  }

  // ── SENSOR READINGS ───────────────────────────────────────────────

  static Future<bool> postReading(SensorReading reading) async {
    try {
      await _localDb.insertReading(reading);
      return true;
    } catch (e) {
      print('[LocalDb] POST Exception: $e');
      return false;
    }
  }

  // ── DASHBOARD ─────────────────────────────────────────────────────

  static Future<DashboardPeaks?> getDashboardPeaks({double hours = 2.0}) async {
    try {
      return await _localDb.getPeaks(hours: hours);
    } catch (e) {
      print('[LocalDb] Peaks Exception: $e');
    }
    return null;
  }

  static Future<List<dynamic>> getDashboardHistory() async {
    // Not typically used frequently, returning empty mock list 
    return [];
  }

  static Future<bool> saveSnapshot({double hours = 2.0}) async {
    // Snapshot feature can be mocked or ignored for local DB
    return true;
  }

  static Future<List<SensorReading>> getReadingHistory({int hours = 24}) async {
    try {
      return await _localDb.getHistory(hours: hours);
    } catch (_) {}
    return [];
  }
}
