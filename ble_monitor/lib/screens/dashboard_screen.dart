import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/classic_bt_service.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  DashboardPeaks? _peaks;
  bool _loading = true;
  String? _error;
  late AnimationController _refreshCtrl;
  late AnimationController _cardCtrl;
  late Animation<double> _cardAnim;
  late AnimationController _pulseCtrl;
  double _selectedHours = 2.0;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refreshCtrl =
        AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
    _cardCtrl =
        AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _cardAnim = CurvedAnimation(parent: _cardCtrl, curve: Curves.easeOut);
    _pulseCtrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 2))
          ..repeat(reverse: true);
    _loadPeaks();

    // Auto-refresh dashboard peaks every 10 seconds
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (mounted && !_loading) _loadPeaks(background: true);
    });

    // Load paired devices for Classic BT
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ClassicBtService>().startAutoScan();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _refreshCtrl.dispose();
    _cardCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPeaks({bool background = false}) async {
    if (!background) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    _refreshCtrl.forward(from: 0);
    final peaks = await ApiService.getDashboardPeaks(hours: _selectedHours);
    setState(() {
      _peaks = peaks;
      _loading = false;
      if (peaks == null) {
        _error = 'Could not connect to server.\nMake sure Django is running locally.';
      }
    });
    _cardCtrl.forward(from: 0);
  }

  Future<void> _saveSnapshot() async {
    final ok = await ApiService.saveSnapshot(hours: _selectedHours);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? '✅ Snapshot saved!' : '❌ Failed to save snapshot'),
        backgroundColor: ok ? AppTheme.accent : AppTheme.danger,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final classic = context.watch<ClassicBtService>();

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.bgSurface,
        title: Text('Dashboard',
            style: GoogleFonts.orbitron(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: AppTheme.textPrimary)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: AppTheme.primary),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          // Simulate button
          IconButton(
            icon: const Icon(Icons.science_outlined, color: AppTheme.accent),
            tooltip: 'Simulate & Upload Data',
            onPressed: () async {
              classic.simulateData();
              await classic.uploadCurrentReading();
              await Future.delayed(const Duration(milliseconds: 500));
              _loadPeaks();
            },
          ),
          // Save snapshot
          IconButton(
            icon: const Icon(Icons.bookmark_outline, color: AppTheme.primary),
            tooltip: 'Save Snapshot',
            onPressed: _saveSnapshot,
          ),
          // Refresh
          RotationTransition(
            turns: Tween(begin: 0.0, end: 1.0).animate(_refreshCtrl),
            child: IconButton(
              icon: const Icon(Icons.refresh, color: AppTheme.primary),
              onPressed: _loading ? null : _loadPeaks,
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadPeaks,
        color: AppTheme.primary,
        backgroundColor: AppTheme.bgCard,
        child: _loading
            ? _buildLoading()
            : _error != null
                ? _buildError()
                : _buildContent(classic),
      ),
    );
  }

  // ── LOADING & ERROR ───────────────────────────────────────────────

  Widget _buildLoading() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(color: AppTheme.primary),
          SizedBox(height: 20),
          Text('Fetching peak values...',
              style: TextStyle(color: AppTheme.textSecondary)),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.signal_wifi_off, color: AppTheme.danger, size: 56),
            const SizedBox(height: 16),
            Text('Connection Error',
                style: GoogleFonts.inter(
                    color: AppTheme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(_error!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                    color: AppTheme.textSecondary, fontSize: 13)),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _loadPeaks,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  // ── MAIN CONTENT ──────────────────────────────────────────────────

  Widget _buildContent(ClassicBtService classic) {
    final p = _peaks!;
    final fmt = DateFormat('MMM d, HH:mm');
    final windowText = p.windowStart != null && p.windowEnd != null
        ? '${fmt.format(p.windowStart!.toLocal())} → ${fmt.format(p.windowEnd!.toLocal())}'
        : 'Last ${_formatTime(_selectedHours)}';

    return FadeTransition(
      opacity: _cardAnim,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Time Selection
          _buildTimeSelector(),
          const SizedBox(height: 16),

          // 2. Serial BT Connection panel
          _buildClassicPanel(classic),
          const SizedBox(height: 16),

          // 3. Live GPS from phone
          _buildLiveGpsCard(classic),
          const SizedBox(height: 16),

          // 4. Live readings (if connected)
          if (classic.latestReading != null) ...[
            _buildSectionTitle('🔴 Live Sensor Readings'),
            const SizedBox(height: 10),
            _buildLiveReadingsGrid(classic.latestReading!),
            const SizedBox(height: 20),
          ],

          // 5. Time window banner
          _buildWindowBanner(windowText, p.totalReadings),
          const SizedBox(height: 20),

          // 6. Peak sensor cards
          _buildSectionTitle('📊 Peak Sensor Values (${_formatTime(_selectedHours)})'),
          const SizedBox(height: 12),
          _buildSensorCard('☢️ Radiation (CPM)', p.peakCpm, 'cpm',
              AppTheme.colorCpm, Icons.radio_button_checked,
              p.peakCpm != null ? _getCpmStatus(p.peakCpm!) : ''),
          const SizedBox(height: 12),
          _buildSensorCard('💨 Pressure', p.peakPressure, 'hPa',
              AppTheme.colorPressure, Icons.compress,
              p.peakPressure != null ? _getPressureStatus(p.peakPressure!) : ''),
          const SizedBox(height: 12),
          _buildSensorCard('🌡️ Temperature', p.peakTemperature, '°C',
              AppTheme.colorTemp, Icons.thermostat_outlined,
              p.peakTemperature != null ? _getTempStatus(p.peakTemperature!) : ''),
          const SizedBox(height: 12),
          _buildSensorCard(
              '📐 Angle', p.peakAngle, '°', AppTheme.colorAngle, Icons.rotate_right, ''),
          const SizedBox(height: 20),

          // 7. Peak GPS location (from readings)
          if (p.peakLatitude != null && p.peakLongitude != null)
            _buildGpsCard(p),

          // 8. Latest reading device info
          if (p.latestReading != null) ...[
            const SizedBox(height: 20),
            _buildLatestReadingCard(p.latestReading!),
          ],

          const SizedBox(height: 20),
          _buildViewHistoryButton(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // ── CLASSIC BT PANEL ──────────────────────────────────────────────

  Widget _buildClassicPanel(ClassicBtService classic) {
    final isConnected = classic.isConnected;
    final color = isConnected ? AppTheme.accent : AppTheme.primary;

    return Container(
      decoration: AppTheme.sensorCard(color),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) => Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isConnected
                        ? AppTheme.accent
                        : AppTheme.primary.withOpacity(0.4 + 0.6 * _pulseCtrl.value),
                    boxShadow: isConnected
                        ? [BoxShadow(color: AppTheme.accent.withOpacity(0.6), blurRadius: 8, spreadRadius: 2)]
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isConnected ? '✅ ${classic.connectedDevice!.name}' : 'Serial BT Status',
                  style: GoogleFonts.inter(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14),
                ),
              ),
              if (!isConnected)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text('CLASSIC',
                      style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 9,
                          fontWeight: FontWeight.w800)),
                ),
            ],
          ),
          const SizedBox(height: 8),

          Text(
            classic.statusMessage,
            style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: 12),

          if (isConnected) ...[
            Row(
              children: [
                _infoChip(Icons.bluetooth_connected, 'Serial Active', AppTheme.primary),
                const SizedBox(width: 8),
                _infoChip(Icons.cable, 'SPP Link', AppTheme.accent),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: classic.disconnect,
                icon: const Icon(Icons.bluetooth_disabled, size: 16, color: AppTheme.danger),
                label: const Text('Disconnect Serial', style: TextStyle(color: AppTheme.danger, fontSize: 13)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppTheme.danger),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ] else ...[
            if (classic.allDevices.isNotEmpty) ...[
              Text('Paired Devices:',
                  style: GoogleFonts.inter(
                      color: AppTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ...classic.allDevices.take(3).map((d) => _buildDeviceRow(d, classic)),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/ble'),
                icon: const Icon(Icons.bluetooth_searching, size: 18),
                label: Text(
                  'Open Bluetooth Scanner',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: AppTheme.bgDark,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeviceRow(BleDevice device, ClassicBtService classic) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.bgCard.withOpacity(0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF1E3A5F)),
      ),
      child: Row(
        children: [
          const Icon(Icons.bluetooth, color: AppTheme.textMuted, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(device.name,
                style: GoogleFonts.inter(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => classic.connect(device),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text('Connect',
                  style: TextStyle(
                      color: AppTheme.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoChip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 13),
          const SizedBox(width: 5),
          Text(label,
              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  // ── LIVE GPS (PHONE) ──────────────────────────────────────────────

  Widget _buildLiveGpsCard(ClassicBtService classic) {
    final gps = classic.phoneGps;
    return Container(
      decoration: AppTheme.sensorCard(AppTheme.colorGps),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) => Icon(
                  Icons.my_location,
                  color: AppTheme.colorGps
                      .withOpacity(0.5 + 0.5 * _pulseCtrl.value),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Text('📍 Live Phone GPS',
                  style: GoogleFonts.inter(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14)),
              const Spacer(),
              if (gps != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.accent.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('LIVE',
                      style: TextStyle(
                          color: AppTheme.accent,
                          fontSize: 10,
                          fontWeight: FontWeight.w800)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (gps == null)
            Row(
              children: [
                const Icon(Icons.location_off, color: AppTheme.textMuted, size: 16),
                const SizedBox(width: 8),
                Text(
                  'GPS not available — enable location permission',
                  style:
                      GoogleFonts.inter(color: AppTheme.textMuted, fontSize: 12),
                ),
              ],
            )
          else ...[
            Row(
              children: [
                _gpsBox('LAT', gps.latitude.toStringAsFixed(6)),
                const SizedBox(width: 10),
                _gpsBox('LON', gps.longitude.toStringAsFixed(6)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _gpsBox('ALT', '${gps.altitude.toStringAsFixed(1)} m'),
                const SizedBox(width: 10),
                _gpsBox('ACC', '±${gps.accuracy.toStringAsFixed(0)} m'),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _gpsBox(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.colorGps.withOpacity(0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    color: AppTheme.colorGps,
                    fontSize: 9,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(value,
                style: GoogleFonts.orbitron(
                    color: AppTheme.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  // ── LIVE READINGS GRID ────────────────────────────────────────────

  Widget _buildLiveReadingsGrid(SensorReading r) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.6,
      children: [
        _liveTile('☢️ CPM', r.cpm, 'cpm', AppTheme.colorCpm),
        _liveTile('🌡️ Temp', r.temperature, '°C', AppTheme.colorTemp),
        _liveTile('💨 Pressure', r.pressure, 'hPa', AppTheme.colorPressure),
        _liveTile('📐 Angle', r.angle, '°', AppTheme.colorAngle),
      ],
    );
  }

  Widget _liveTile(String label, double? value, String unit, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: AppTheme.sensorCard(color),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text(
            value != null ? '${value.toStringAsFixed(1)} $unit' : '--',
            style: GoogleFonts.orbitron(
                color: AppTheme.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  // ── WINDOW BANNER ─────────────────────────────────────────────────

  Widget _buildWindowBanner(String windowText, int count) {
    return Container(
      decoration:
          AppTheme.glassCard(borderColor: AppTheme.primary.withOpacity(0.3)),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.access_time, color: AppTheme.primary, size: 18),
              ),
              const SizedBox(width: 10),
               Expanded(
                child: Text('${_formatTime(_selectedHours)} Peak Window',
                    style: TextStyle(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.accent.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.accent.withOpacity(0.4)),
                ),
                child: Text('$count readings',
                    style: const TextStyle(
                        color: AppTheme.accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(windowText,
              style: GoogleFonts.inter(
                  color: AppTheme.textSecondary, fontSize: 12)),
          if (count == 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  const Icon(Icons.lightbulb_outline,
                      color: AppTheme.warning, size: 16),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'No readings yet. Connect ESP device or tap 🧪 to simulate.',
                      style: TextStyle(color: AppTheme.warning, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(title,
        style: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary));
  }

  // ── SENSOR CARD ───────────────────────────────────────────────────

  Widget _buildSensorCard(String title, double? value, String unit,
      Color color, IconData icon, String statusText) {
    return Container(
      decoration: AppTheme.sensorCard(color),
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withOpacity(0.15),
              border: Border.all(color: color.withOpacity(0.4), width: 1.5),
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.inter(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      value != null ? value.toStringAsFixed(2) : '--',
                      style: GoogleFonts.orbitron(
                          color: AppTheme.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(unit,
                          style: GoogleFonts.inter(
                              color: color,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (statusText.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: color.withOpacity(0.15),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withOpacity(0.3)),
              ),
              child: Text(statusText,
                  style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  // ── GPS CARD (Peak reading GPS) ───────────────────────────────────

  Widget _buildGpsCard(DashboardPeaks p) {
    return Container(
      decoration: AppTheme.sensorCard(AppTheme.colorGps),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.location_on, color: AppTheme.colorGps, size: 22),
              const SizedBox(width: 10),
              Text('GPS at Peak Reading',
                  style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _coordBox('LAT', p.peakLatitude!, AppTheme.colorGps),
              const SizedBox(width: 12),
              _coordBox('LON', p.peakLongitude!, AppTheme.colorGps),
            ],
          ),
          if (p.peakAltitude != null) ...[
            const SizedBox(height: 10),
            _coordBox('ALT', p.peakAltitude!, AppTheme.colorGps, suffix: ' m'),
          ],
        ],
      ),
    );
  }

  Widget _coordBox(String label, double value, Color color, {String suffix = ''}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    color: color, fontSize: 10, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              '${value.toStringAsFixed(6)}$suffix',
              style: GoogleFonts.orbitron(
                  color: AppTheme.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  // ── LATEST READING CARD ───────────────────────────────────────────

  Widget _buildLatestReadingCard(SensorReading r) {
    final time = r.recordedAt != null
        ? DateFormat('MMM d, HH:mm:ss').format(r.recordedAt!.toLocal())
        : 'Unknown';
    return Container(
      decoration: AppTheme.glassCard(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sensors, color: AppTheme.primary, size: 18),
              const SizedBox(width: 8),
              Text('Latest DB Reading',
                  style: GoogleFonts.inter(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14)),
              const Spacer(),
              Text(time,
                  style: GoogleFonts.inter(
                      color: AppTheme.textMuted, fontSize: 10)),
            ],
          ),
          const SizedBox(height: 10),
          Text(r.deviceName ?? 'Unknown Device',
              style: GoogleFonts.inter(
                  color: AppTheme.textSecondary, fontSize: 12)),
          if (r.deviceMac != null)
            Text(r.deviceMac!,
                style: GoogleFonts.inter(
                    color: AppTheme.textMuted, fontSize: 10)),
        ],
      ),
    );
  }

  Widget _buildViewHistoryButton() {
    return OutlinedButton.icon(
      onPressed: () => Navigator.pushNamed(context, '/history'),
      icon: const Icon(Icons.history, color: AppTheme.primary),
      label: const Text('View History',
          style: TextStyle(color: AppTheme.primary)),
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: AppTheme.primary),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  // ── STATUS HELPERS ────────────────────────────────────────────────

  String _getCpmStatus(double cpm) {
    if (cpm < 10) return 'Normal';
    if (cpm < 50) return 'Elevated';
    if (cpm < 100) return 'High';
    return '⚠️ ALERT';
  }

  String _getPressureStatus(double hpa) {
    if (hpa < 980) return 'Low';
    if (hpa < 1020) return 'Normal';
    return 'High';
  }

  String _getTempStatus(double temp) {
    if (temp < 0) return 'Freezing';
    if (temp < 15) return 'Cold';
    if (temp < 27) return 'Normal';
    if (temp < 35) return 'Warm';
    return '🔥 Hot';
  }

  // ── TIME SELECTOR HELPERS ──────────────────────────────────────────

  String _formatTime(double hours) {
    if (hours < 1.0) {
      return '${(hours * 60).round()}min';
    }
    return '${hours.toStringAsFixed(hours == hours.toInt() ? 0 : 1)}hour';
  }

  Widget _buildTimeSelector() {
    return Container(
      decoration: AppTheme.glassCard(),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Select Time Window',
              style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _timeChip('10min', 10 / 60),
              _timeChip('30min', 30 / 60),
              _timeChip('1hour', 1.0),
              _timeChip('2hour', 2.0),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timeChip(String label, double value) {
    final isSelected = (_selectedHours - value).abs() < 0.01;
    return GestureDetector(
      onTap: () {
        if (!isSelected) {
          setState(() {
            _selectedHours = value;
          });
          _loadPeaks();
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primary.withOpacity(0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppTheme.primary : AppTheme.textMuted.withOpacity(0.3),
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            color: isSelected ? AppTheme.primary : AppTheme.textSecondary,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
