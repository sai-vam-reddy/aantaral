import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/api_service.dart';

class AuthProvider extends ChangeNotifier {
  UserModel? _user;
  bool _isLoading = false;
  String? _error;
  bool _isLoggedIn = false;

  UserModel? get user => _user;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isLoggedIn => _isLoggedIn;
  bool get isAdmin => _user?.role == 'admin';

  Future<void> checkAuthStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('access_token');
    if (token != null) {
      _isLoggedIn = true;
      final profile = await ApiService.getProfile();
      if (profile != null) {
        _user = profile;
      } else {
        // Token might be expired
        final role = prefs.getString('user_role') ?? 'user';
        final username = prefs.getString('username') ?? '';
        final userId = prefs.getInt('user_id') ?? 0;
        _user = UserModel(
          id: userId,
          username: username,
          email: '',
          firstName: '',
          lastName: '',
          role: role,
        );
      }
      notifyListeners();
    }
  }

  Future<bool> login(String username, String password) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    final result = await ApiService.login(username, password);

    _isLoading = false;
    if (result['success'] == true) {
      _isLoggedIn = true;
      final data = result['data'];
      _user = UserModel(
        id: data['user_id'] ?? 0,
        username: data['username'] ?? username,
        email: data['email'] ?? '',
        firstName: '',
        lastName: '',
        role: data['role'] ?? 'user',
      );
      notifyListeners();
      return true;
    } else {
      _error = result['error'] ?? 'Login failed';
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();
    await ApiService.logout();
    _user = null;
    _isLoggedIn = false;
    _isLoading = false;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
