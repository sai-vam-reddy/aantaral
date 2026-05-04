import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/classic_bt_service.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  late AnimationController _fadeCtrl;
  late AnimationController _particleCtrl;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _particleCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 4))
      ..repeat();
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _fadeCtrl.forward();
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _particleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final classic = context.watch<ClassicBtService>();
    final user = auth.user;

    final activeDevice = classic.connectedDevice;
    final r = classic.latestReading;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Background Image ─────────────────────────────────────
          Image.asset(
            'assets/images/home_bg.png',
            fit: BoxFit.cover,
          ),
          // Dark overlay gradient
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withOpacity(0.3),
                  Colors.black.withOpacity(0.7),
                  AppTheme.bgDark.withOpacity(0.95),
                ],
              ),
            ),
          ),

          // ── Content ──────────────────────────────────────────────
          SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Column(
                children: [
                  _buildTopBar(auth, user),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 24),
                          _buildWelcomeBanner(user, auth),
                          const SizedBox(height: 28),
                           _buildStatusCard(classic, activeDevice),
                          const SizedBox(height: 24),
                          _buildActionGrid(context),
                          const SizedBox(height: 24),
                          if (r != null) _buildLiveReadings(r),
                          const SizedBox(height: 24),
                          if (auth.isAdmin) _buildAdminBadge(),
                          const SizedBox(height: 40),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── TOP BAR ─────────────────────────────────────────────────────────────────

  Widget _buildTopBar(AuthProvider auth, user) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 0),
      child: Row(
        children: [
          Text(
            'ANTARAAL',
            style: GoogleFonts.orbitron(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: AppTheme.primary,
              letterSpacing: 2,
            ),
          ),
          const Spacer(),
          // Profile avatar with popup menu
          _buildProfileMenu(auth, user),
        ],
      ),
    );
  }

  Widget _buildProfileMenu(AuthProvider auth, user) {
    return PopupMenuButton<String>(
      offset: const Offset(0, 50),
      color: AppTheme.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFF1E3A5F), width: 1),
      ),
      onSelected: (value) async {
        if (value == 'dashboard') {
          Navigator.pushNamed(context, '/dashboard');
        } else if (value == 'ble') {
          Navigator.pushNamed(context, '/ble');
        } else if (value == 'history') {
          Navigator.pushNamed(context, '/history');
        } else if (value == 'logout') {
          _showLogoutDialog(auth);
        }
      },
      itemBuilder: (_) => [
        _menuItem(Icons.person_outline, 'Profile', 'profile_info', subtitle: user?.displayName ?? ''),
        const PopupMenuDivider(),
        _menuItem(Icons.dashboard_outlined, 'Dashboard', 'dashboard'),
        _menuItem(Icons.cable, 'Serial Scanner', 'ble'),
        _menuItem(Icons.history, 'History', 'history'),
        const PopupMenuDivider(),
        _menuItem(Icons.logout, 'Logout', 'logout', color: AppTheme.danger),
      ],
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            colors: [AppTheme.primary, AppTheme.secondary],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(color: AppTheme.primary.withOpacity(0.4), blurRadius: 12, spreadRadius: 1),
          ],
        ),
        child: CircleAvatar(
          radius: 22,
          backgroundColor: Colors.transparent,
          child: Text(
            (user?.displayName.isNotEmpty == true)
                ? user!.displayName[0].toUpperCase()
                : 'U',
            style: GoogleFonts.orbitron(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(IconData icon, String label, String value,
      {String? subtitle, Color? color}) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, color: color ?? AppTheme.primary, size: 20),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      color: color ?? AppTheme.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600)),
              if (subtitle != null)
                Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }

  void _showLogoutDialog(AuthProvider auth) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppTheme.bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Logout', style: TextStyle(color: AppTheme.textPrimary)),
        content: const Text('Are you sure you want to sign out?',
            style: TextStyle(color: AppTheme.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await auth.logout();
              if (mounted) Navigator.pushReplacementNamed(context, '/login');
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
            child: const Text('Logout', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ── WELCOME BANNER ───────────────────────────────────────────────────────────

  Widget _buildWelcomeBanner(user, AuthProvider auth) {
    return Container(
      decoration: AppTheme.glassCard(),
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Welcome back,',
                  style: GoogleFonts.inter(fontSize: 13, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  user?.displayName ?? user?.username ?? 'User',
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: auth.isAdmin
                        ? AppTheme.secondary.withOpacity(0.2)
                        : AppTheme.primary.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: auth.isAdmin
                          ? AppTheme.secondary.withOpacity(0.5)
                          : AppTheme.primary.withOpacity(0.3),
                    ),
                  ),
                  child: Text(
                    auth.isAdmin ? '⭐ Admin' : '👤 User',
                    style: TextStyle(
                      color: auth.isAdmin ? AppTheme.secondary : AppTheme.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Animated BLE icon
          AnimatedBuilder(
            animation: _particleCtrl,
            builder: (_, __) {
              final t = _particleCtrl.value;
              return Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppTheme.primary.withOpacity(0.3 + 0.4 * (0.5 + 0.5 * math.sin(t * 2 * math.pi))),
                    width: 2,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Image.asset('assets/images/logo.png'),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ── CONNECTION STATUS ────────────────────────────────────────────────────────

  Widget _buildStatusCard(dynamic service, BleDevice? device) {
    final isConnected = device != null;
    final color = isConnected ? AppTheme.accent : AppTheme.textMuted;
    return Container(
      decoration: AppTheme.sensorCard(color),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: isConnected
                  ? [BoxShadow(color: color.withOpacity(0.6), blurRadius: 8, spreadRadius: 2)]
                  : null,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isConnected ? 'Connected (Serial)' : 'No Device Connected',
                  style: GoogleFonts.inter(
                      color: AppTheme.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(
                  isConnected ? (device.name) : 'Go to Serial Scanner to connect',
                  style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          if (isConnected)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.accent.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${device.rssi} dBm',
                style: TextStyle(color: AppTheme.accent, fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }

  // ── ACTION GRID ──────────────────────────────────────────────────────────────

  Widget _buildActionGrid(BuildContext context) {
    final classic = context.read<ClassicBtService>();
    final actions = [
      _ActionItem(
        icon: Icons.sensors,
        label: 'Live Dashboard',
        subtitle: 'Real-time DATA packets',
        color: AppTheme.accent,
        onTap: () => Navigator.pushNamed(context, '/live'),
      ),
      _ActionItem(
        icon: Icons.dashboard_outlined,
        label: 'Dashboard',
        subtitle: 'Peak Trends',
        color: AppTheme.primary,
        onTap: () => Navigator.pushNamed(context, '/dashboard'),
      ),
      _ActionItem(
        icon: Icons.cable,
        label: 'Serial Scanner',
        subtitle: classic.isScanning ? 'Scanning...' : 'Classic Bluetooth',
        color: AppTheme.colorPressure,
        onTap: () => Navigator.pushNamed(context, '/ble'),
      ),
      _ActionItem(
        icon: Icons.history,
        label: 'History',
        subtitle: 'Past Snapshots',
        color: AppTheme.colorAngle,
        onTap: () => Navigator.pushNamed(context, '/history'),
      ),
      _ActionItem(
        icon: Icons.cloud_upload_outlined,
        label: 'Upload Data',
        subtitle: 'Sync to Server',
        color: AppTheme.colorCpm,
        onTap: () async {
          classic.simulateData(); // Demo: generate data
          final ok = await classic.uploadCurrentReading();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(ok ? '✅ Data uploaded!' : '❌ Upload failed'),
              backgroundColor: ok ? AppTheme.accent : AppTheme.danger,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ));
          }
        },
      ),
    ];

    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 14,
      crossAxisSpacing: 14,
      childAspectRatio: 1.35,
      children: actions.map(_buildActionCard).toList(),
    );
  }

  Widget _buildActionCard(_ActionItem item) {
    return GestureDetector(
      onTap: item.onTap,
      child: Container(
        decoration: AppTheme.sensorCard(item.color),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: item.color.withOpacity(0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(item.icon, color: item.color, size: 22),
            ),
            const Spacer(),
            Text(item.label,
                style: GoogleFonts.inter(
                    color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
            Text(item.subtitle,
                style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  // ── LIVE READINGS PREVIEW ────────────────────────────────────────────────────

  Widget _buildLiveReadings(SensorReading r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Live Readings',
          style: GoogleFonts.inter(
              fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _miniValue('CPM', r.cpm?.toStringAsFixed(1), AppTheme.colorCpm, '☢️'),
            const SizedBox(width: 10),
            _miniValue('Temp', r.temperature != null ? '${r.temperature!.toStringAsFixed(1)}°C' : '--', AppTheme.colorTemp, '🌡️'),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _miniValue('Pressure', r.pressure != null ? '${r.pressure!.toStringAsFixed(0)} hPa' : '--', AppTheme.colorPressure, '💨'),
            const SizedBox(width: 10),
            _miniValue('Angle', r.angle != null ? '${r.angle!.toStringAsFixed(1)}°' : '--', AppTheme.colorAngle, '📐'),
          ],
        ),
      ],
    );
  }

  Widget _miniValue(String label, String? value, Color color, String emoji) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.sensorCard(color),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$emoji $label', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              value ?? '--',
              style: GoogleFonts.orbitron(
                  color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdminBadge() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.sensorCard(AppTheme.secondary),
      child: Row(
        children: [
          const Icon(Icons.admin_panel_settings, color: AppTheme.secondary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Admin Panel',
                    style: GoogleFonts.inter(
                        color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
                Text('You have full access to all user data',
                    style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 11)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.secondary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text('Admin', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _ActionItem {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  const _ActionItem({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });
}

