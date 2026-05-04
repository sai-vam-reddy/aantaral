import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/classic_bt_service.dart';
import '../services/api_service.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

class LiveDashboardScreen extends StatefulWidget {
  const LiveDashboardScreen({super.key});

  @override
  State<LiveDashboardScreen> createState() => _LiveDashboardScreenState();
}

class _LiveDashboardScreenState extends State<LiveDashboardScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseCtrl;
  late AnimationController _flashCtrl;
  late Animation<double> _flashAnim;

  // History of last N packets for the scrollable log
  final List<SensorReading> _packetLog = [];
  static const int _maxLog = 50;

  // Track previous reading to detect updates
  SensorReading? _prevReading;
  double? _peak10minCpm;
  Timer? _peakTimer;

  @override
  void initState() {
    super.initState();
    _peakTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      _loadPeak();
    });
    _loadPeak();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _flashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _flashAnim = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(parent: _flashCtrl, curve: Curves.easeOut),
    );

    // Initial load for Classic BT
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ClassicBtService>().startAutoScan();
    });
  }

  @override
  void dispose() {
    _peakTimer?.cancel();
    _pulseCtrl.dispose();
    _flashCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPeak() async {
    try {
      final p = await ApiService.getDashboardPeaks(hours: 10 / 60);
      if (mounted && p != null) {
        setState(() {
          _peak10minCpm = p.peakCpm;
        });
      }
    } catch (_) {}
  }

  void _onNewReading(SensorReading r) {
    // Treat as new if packet number changed OR if it's been > 200ms since the last one
    final bool isNewArrival = _prevReading == null ||
        _prevReading!.packetNumber != r.packetNumber ||
        (r.recordedAt != null && _prevReading!.recordedAt != null &&
         r.recordedAt!.difference(_prevReading!.recordedAt!).inMilliseconds > 200);

    if (isNewArrival) {
      _packetLog.insert(0, r);
      if (_packetLog.length > _maxLog) _packetLog.removeLast();
      _prevReading = r;
      _flashCtrl.forward(from: 0);
    }
  }

  Future<void> _openMapLink(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: AppTheme.accent, size: 18),
              const SizedBox(width: 8),
              const Text('Copied to clipboard!'),
            ],
          ),
          backgroundColor: AppTheme.bgCard,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final classic = context.watch<ClassicBtService>();

    final BleDevice? activeDevice = classic.connectedDevice;
    final SensorReading? r = classic.latestReading;

    // Log new packets
    if (r != null && (_prevReading == null || (r.recordedAt != null && r.recordedAt != _prevReading?.recordedAt))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onNewReading(r);
      });
    }

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: _buildAppBar(classic, activeDevice),
      body: Column(
        children: [
          // Connection status bar
          _buildStatusBanner(classic, activeDevice),

          Expanded(
            key: ValueKey(r?.recordedAt?.millisecondsSinceEpoch ?? 0),
            child: r == null
                ? _buildNoDataState(classic)
                : _buildDashboard(classic, r),
          ),
        ],
      ),
    );
  }

  // ── APP BAR ───────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar(dynamic service, BleDevice? device) {
    final bool isConnected = device != null;
    return AppBar(
      backgroundColor: AppTheme.bgSurface,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios, color: AppTheme.primary),
        onPressed: () => Navigator.pop(context),
      ),
      title: Row(
        children: [
          // Pulsing dot
          AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (_, __) => Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isConnected ? AppTheme.accent : AppTheme.textMuted,
                boxShadow: isConnected
                    ? [
                        BoxShadow(
                          color: AppTheme.accent.withOpacity(0.4),
                          blurRadius: 6 * _pulseCtrl.value,
                          spreadRadius: 2 * _pulseCtrl.value,
                        )
                      ]
                    : null,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'LIVE DASHBOARD',
                style: GoogleFonts.orbitron(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                  color: AppTheme.textPrimary,
                ),
              ),
              if (isConnected)
                Text(
                  device.isClassic ? 'via Serial BT' : 'via BLE',
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textMuted,
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.science_outlined, color: AppTheme.accent),
          tooltip: 'Simulate DATA packet',
          onPressed: () {
            service.simulateData();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('🧪 Simulated DATA packet generated'),
                backgroundColor: AppTheme.bgCard,
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
        ),
        if (isConnected)
          IconButton(
            icon: const Icon(Icons.cloud_upload_outlined, color: AppTheme.primary),
            tooltip: 'Upload Current Reading',
            onPressed: () async {
              final ok = await service.uploadCurrentReading();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(ok ? '✅ Technical data uploaded' : '❌ Upload failed (Login required)'),
                    backgroundColor: ok ? AppTheme.bgCard : AppTheme.danger,
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
          ),
        if (isConnected)
          IconButton(
            icon: const Icon(Icons.bluetooth_disabled, color: AppTheme.danger),
            onPressed: () => service.disconnect(),
            tooltip: 'Disconnect',
          ),
      ],
    );
  }

  // ── STATUS BANNER ─────────────────────────────────────────────────

  Widget _buildStatusBanner(ClassicBtService service, BleDevice? device) {
    final isConnected = device != null;
    final color = isConnected ? AppTheme.accent : AppTheme.textMuted;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (_, __) => Icon(
              isConnected ? Icons.cable : Icons.bluetooth_disabled,
              color: isConnected
                  ? color.withOpacity(0.6 + 0.4 * _pulseCtrl.value)
                  : AppTheme.textMuted,
              size: 16,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isConnected
                  ? 'Connected to ${device.name} (${device.id})'
                  : 'Device Disconnected',
              style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (isConnected)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withOpacity(0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'LIVE',
                style: GoogleFonts.orbitron(
                  color: color,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── NO DATA STATE ─────────────────────────────────────────────────

  Widget _buildNoDataState(ClassicBtService service) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (_, __) => Icon(
                Icons.cable,
                color: AppTheme.textMuted.withOpacity(0.3 + 0.4 * _pulseCtrl.value),
                size: 80,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Waiting for Serial Data...',
              style: GoogleFonts.orbitron(
                color: AppTheme.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Connected via Serial BT. Send data in DATA: format\nto see real-time updates here.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(color: AppTheme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Container(
              margin: const EdgeInsets.symmetric(vertical: 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.primary.withOpacity(0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '📡 Expected packet format from ESP32:',
                    style: GoogleFonts.inter(
                      color: AppTheme.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'DATA:[packet#]:[CPM]:[angle]:[temp]:[pressure]:[lat,lon]: maplink',
                    style: GoogleFonts.sourceCodePro(
                      color: AppTheme.accent,
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Example:\nDATA:42:15.2:45.0:22.1:1013.0:17.385044,78.486671:\nhttps://maps.google.com/?q=17.385044,78.486671',
                    style: GoogleFonts.sourceCodePro(
                      color: AppTheme.textMuted,
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => Navigator.pushNamed(context, '/ble'),
                  icon: const Icon(Icons.bluetooth_searching, size: 18),
                  label: const Text('Scan & Connect'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: AppTheme.bgDark,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    service.simulateData();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('🧪 Simulated packet generated'),
                        backgroundColor: AppTheme.bgCard,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.science_outlined, size: 18, color: AppTheme.accent),
                  label: const Text('Try Simulate', style: TextStyle(color: AppTheme.accent)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppTheme.accent),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── MAIN DASHBOARD ────────────────────────────────────────────────

  Widget _buildDashboard(dynamic service, SensorReading r) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // 1. Packet header
        _buildPacketHeader(r),
        const SizedBox(height: 12),

        // 2. Raw packet string display
        _buildRawPacketCard(r),
        const SizedBox(height: 12),

        // 2.1 Peak CPM Box (Added as per user request)
        _buildPeakCpmBox(),
        const SizedBox(height: 16),

        // 3. Sensor tiles grid
        _buildSectionLabel('📊 SENSOR READINGS'),
        const SizedBox(height: 10),
        _buildSensorGrid(r),
        const SizedBox(height: 16),

        // 4. GPS card with map link
        _buildSectionLabel('📍 LOCATION'),
        const SizedBox(height: 10),
        _buildGpsCard(r, service),
        const SizedBox(height: 16),

        // 5. Formatted packet breakdowns
        _buildSectionLabel('📦 PACKET BREAKDOWN'),
        const SizedBox(height: 10),
        _buildPacketBreakdown(r),
        const SizedBox(height: 16),

        // 6. Packet log history
        if (_packetLog.length > 1) ...[ 
          _buildSectionLabel('📜 PACKET LOG  (last ${_packetLog.length})'),
          const SizedBox(height: 10),
          _buildPacketLog(),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  // ── PACKET HEADER ─────────────────────────────────────────────────

  Widget _buildPacketHeader(SensorReading r) {
    return AnimatedBuilder(
      animation: _flashAnim,
      builder: (_, __) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppTheme.bgCard,
              AppTheme.accent.withOpacity(0.05 + 0.15 * _flashAnim.value),
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppTheme.accent.withOpacity(0.2 + 0.3 * _flashAnim.value),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.accent.withOpacity(0.1 * _flashAnim.value),
              blurRadius: 10,
            )
          ],
        ),
        child: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.accent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'PKT #${r.packetNumber}',
                        style: GoogleFonts.orbitron(
                          color: AppTheme.bgDark,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'ACTIVE RECEPTION',
                      style: GoogleFonts.inter(
                        color: AppTheme.accent,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Last data received at ${r.recordedAt != null ? _formatTime(r.recordedAt!) : '--'}',
                  style: GoogleFonts.inter(color: AppTheme.textMuted, fontSize: 10),
                ),
              ],
            ),
            const Spacer(),
            // Activity Pulse
            SizedBox(
              width: 32,
              height: 32,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.accent,
                    ),
                  ),
                  _buildPulseRing(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPulseRing() {
    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (context, child) {
        return Container(
          width: 12 + (20 * _pulseCtrl.value),
          height: 12 + (20 * _pulseCtrl.value),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppTheme.accent.withOpacity(1.0 - _pulseCtrl.value),
              width: 1.5,
            ),
          ),
        );
      },
    );
  }

  // ── RAW PACKET CARD ───────────────────────────────────────────────

  Widget _buildRawPacketCard(SensorReading r) {
    final raw = r.rawPacket ?? r.formattedPacket;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF060F1D),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.accent.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.terminal, color: AppTheme.accent, size: 16),
              const SizedBox(width: 8),
              Text(
                'RAW PACKET',
                style: GoogleFonts.inter(
                  color: AppTheme.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => _copyToClipboard(raw),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.accent.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.accent.withOpacity(0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.copy, color: AppTheme.accent, size: 12),
                      const SizedBox(width: 4),
                      Text(
                        'Copy',
                        style: TextStyle(
                          color: AppTheme.accent,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: _flashAnim,
            builder: (_, __) => Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.accent
                    .withOpacity(0.03 + 0.05 * _flashAnim.value),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                raw,
                style: GoogleFonts.sourceCodePro(
                  color: AppTheme.accent,
                  fontSize: 11.5,
                  height: 1.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeakCpmBox() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.colorCpm.withOpacity(0.3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.colorCpm.withOpacity(0.1),
            blurRadius: 10,
          )
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.colorCpm.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: const Text('☢️', style: TextStyle(fontSize: 18)),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '10min PEAK CPM',
                style: GoogleFonts.inter(
                  color: AppTheme.colorCpm,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Calculated from server history',
                style: GoogleFonts.inter(
                  color: AppTheme.textMuted,
                  fontSize: 9,
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            _peak10minCpm != null ? _peak10minCpm!.toStringAsFixed(1) : '--',
            style: GoogleFonts.orbitron(
              color: AppTheme.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'cpm',
            style: GoogleFonts.inter(
              color: AppTheme.colorCpm,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ── SENSOR GRID ───────────────────────────────────────────────────

  Widget _buildSensorGrid(SensorReading r) {
    return GridView.count(
      crossAxisCount: 2,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.5,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        _sensorTile(
          icon: '☢️',
          label: 'CPM',
          field: 'Radiation',
          value: r.cpm,
          unit: 'cpm',
          color: AppTheme.colorCpm,
          status: r.cpm != null ? _cpmStatus(r.cpm!) : null,
        ),
        _sensorTile(
          icon: '📐',
          label: 'ANGLE',
          field: 'Tilt',
          value: r.angle,
          unit: '°',
          color: AppTheme.colorAngle,
        ),
        _sensorTile(
          icon: '🌡️',
          label: 'TEMP',
          field: 'Temperature',
          value: r.temperature,
          unit: '°C',
          color: AppTheme.colorTemp,
          status: r.temperature != null ? _tempStatus(r.temperature!) : null,
        ),
        _sensorTile(
          icon: '💨',
          label: 'PRESSURE',
          field: 'Atm Pressure',
          value: r.pressure,
          unit: 'hPa',
          color: AppTheme.colorPressure,
          status: r.pressure != null ? _pressureStatus(r.pressure!) : null,
        ),
      ],
    );
  }

  Widget _sensorTile({
    required String icon,
    required String label,
    required String field,
    required double? value,
    required String unit,
    required Color color,
    String? status,
  }) {
    return AnimatedBuilder(
      animation: _flashAnim,
      builder: (_, __) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppTheme.bgCard,
              color.withOpacity(0.08 + 0.05 * _flashAnim.value),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: color.withOpacity(0.25 + 0.2 * _flashAnim.value),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(icon, style: const TextStyle(fontSize: 14)),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
                if (status != null) ...[ 
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        color: color,
                        fontSize: 7,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value != null ? value.toStringAsFixed(1) : '--',
                style: GoogleFonts.orbitron(
                  color: value != null ? AppTheme.textPrimary : AppTheme.textMuted,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              unit,
              style: TextStyle(
                color: color.withOpacity(0.8),
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── GPS CARD ──────────────────────────────────────────────────────

  Widget _buildGpsCard(SensorReading r, dynamic service) {
    final lat = r.latitude;
    final lon = r.longitude;
    final mapLink = r.mapLink;
    final hasGps = lat != null && lon != null && lat != 0 && lon != 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.sensorCard(AppTheme.colorGps),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) => Icon(
                  Icons.location_on,
                  color: AppTheme.colorGps.withOpacity(0.5 + 0.5 * _pulseCtrl.value),
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                hasGps ? '📡 GPS DATA' : '📱 Phone GPS',
                style: GoogleFonts.inter(
                  color: AppTheme.colorGps,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              if (hasGps)
                GestureDetector(
                  onTap: () => _copyToClipboard(
                      '${lat.toStringAsFixed(6)}, ${lon.toStringAsFixed(6)}'),
                  child: const Icon(Icons.copy, color: AppTheme.textMuted, size: 16),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!hasGps)
            Row(
              children: [
                const Icon(Icons.location_off, color: AppTheme.textMuted, size: 16),
                const SizedBox(width: 8),
                Text(
                  service.phoneGps != null
                      ? 'Using phone GPS fallback'
                      : 'No GPS data available',
                  style: GoogleFonts.inter(
                      color: AppTheme.textMuted, fontSize: 12),
                ),
              ],
            )
          else ...[ 
            // Coordinate boxes
            Row(
              children: [
                _coordBox('LAT', lat.toStringAsFixed(6)),
                const SizedBox(width: 10),
                _coordBox('LON', lon.toStringAsFixed(6)),
              ],
            ),
            if (r.altitude != null) ...[ 
              const SizedBox(height: 8),
              _coordBox('ALT', '${r.altitude!.toStringAsFixed(1)} m'),
            ],
            const SizedBox(height: 14),

            // Map link display
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF060F1D),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.colorGps.withOpacity(0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MAP LINK',
                    style: GoogleFonts.inter(
                      color: AppTheme.colorGps,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (mapLink != null) ...[
                    SelectableText(
                      mapLink,
                      style: GoogleFonts.sourceCodePro(
                        color: AppTheme.textSecondary,
                        fontSize: 9.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _openMapLink(mapLink),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: AppTheme.colorGps.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: AppTheme.colorGps.withOpacity(0.4)),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.map_outlined,
                                      color: AppTheme.colorGps, size: 16),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Open in Maps',
                                    style: GoogleFonts.inter(
                                      color: AppTheme.colorGps,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _copyToClipboard(mapLink),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.colorGps.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: AppTheme.colorGps.withOpacity(0.3)),
                            ),
                            child: const Icon(Icons.link,
                                color: AppTheme.colorGps, size: 16),
                          ),
                        ),
                      ],
                    ),
                  ] else
                    Text(
                      'N/A',
                      style: GoogleFonts.inter(
                          color: AppTheme.textMuted, fontSize: 11),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _coordBox(String label, String value) {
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
                style: const TextStyle(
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

  // ── PACKET BREAKDOWN ─────────────────────────────────────────────

  Widget _buildPacketBreakdown(SensorReading r) {
    final fields = [
      _PacketField('DATA', r.rawPacket != null ? '(raw from device)' : '(formatted)', AppTheme.primary),
      _PacketField('[packet#]', '#${r.packetNumber ?? 0}', AppTheme.colorAngle),
      _PacketField('[CPM]', r.cpm != null ? '${r.cpm!.toStringAsFixed(1)} cpm' : '--', AppTheme.colorCpm),
      _PacketField('[angle]', r.angle != null ? '${r.angle!.toStringAsFixed(1)}°' : '--', AppTheme.colorAngle),
      _PacketField('[temp]', r.temperature != null ? '${r.temperature!.toStringAsFixed(1)} °C' : '--', AppTheme.colorTemp),
      _PacketField('[pressure]', r.pressure != null ? '${r.pressure!.toStringAsFixed(1)} hPa' : '--', AppTheme.colorPressure),
      _PacketField('[lat,lon]',
          (r.latitude != null && r.longitude != null)
              ? '${r.latitude!.toStringAsFixed(6)}, ${r.longitude!.toStringAsFixed(6)}'
              : '--',
          AppTheme.colorGps),
      _PacketField('[maplink]', r.mapLink ?? 'N/A', AppTheme.colorGps),
    ];

    return Container(
      decoration: AppTheme.glassCard(),
      child: Column(
        children: fields.asMap().entries.map((e) {
          final i = e.key;
          final f = e.value;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              border: i < fields.length - 1
                  ? const Border(
                      bottom: BorderSide(color: Color(0xFF1A2E4A), width: 1))
                  : null,
            ),
            child: Row(
              children: [
                // Field label
                Container(
                  width: 90,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: f.color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    f.name,
                    style: GoogleFonts.sourceCodePro(
                      color: f.color,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    f.value,
                    style: GoogleFonts.inter(
                      color: AppTheme.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  // ── PACKET LOG ────────────────────────────────────────────────────

  Widget _buildPacketLog() {
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: const Color(0xFF060F1D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primary.withOpacity(0.15)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                const Icon(Icons.history, color: AppTheme.textMuted, size: 14),
                const SizedBox(width: 6),
                Text('PACKET HISTORY',
                    style: GoogleFonts.inter(
                      color: AppTheme.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    )),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFF1A2E4A)),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: _packetLog.length,
              itemBuilder: (_, i) {
                final p = _packetLog[i];
                final isLatest = i == 0;
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isLatest
                        ? AppTheme.primary.withOpacity(0.06)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: isLatest
                        ? Border.all(color: AppTheme.primary.withOpacity(0.2))
                        : null,
                  ),
                  child: Row(
                    children: [
                      Text(
                        '#${p.packetNumber ?? i}',
                        style: GoogleFonts.orbitron(
                          color: isLatest ? AppTheme.primary : AppTheme.textMuted,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          p.rawPacket ?? p.formattedPacket,
                          style: GoogleFonts.sourceCodePro(
                            color: isLatest
                                ? AppTheme.textPrimary
                                : AppTheme.textMuted,
                            fontSize: 9,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        p.recordedAt != null ? _formatTimeShort(p.recordedAt!) : '',
                        style: GoogleFonts.inter(
                            color: AppTheme.textMuted, fontSize: 8),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── HELPERS ───────────────────────────────────────────────────────

  Widget _buildSectionLabel(String label) {
    return Text(
      label,
      style: GoogleFonts.inter(
        color: AppTheme.textSecondary,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _rssiBadge(int rssi) {
    final color = rssi > -60
        ? AppTheme.accent
        : rssi > -75
            ? AppTheme.warning
            : AppTheme.danger;
    return Column(
      children: [
        Icon(Icons.signal_cellular_alt, color: color, size: 20),
        Text('$rssi',
            style: TextStyle(
                color: color, fontSize: 9, fontWeight: FontWeight.w700)),
        Text('dBm', style: TextStyle(color: color.withOpacity(0.6), fontSize: 7)),
      ],
    );
  }

  String _formatTime(DateTime dt) {
    final l = dt.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}:'
        '${l.second.toString().padLeft(2, '0')}  '
        '${l.day}/${l.month}/${l.year}';
  }

  String _formatTimeShort(DateTime dt) {
    final l = dt.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}:'
        '${l.second.toString().padLeft(2, '0')}';
  }

  String _cpmStatus(double v) {
    if (v < 10) return 'Normal';
    if (v < 50) return 'Elevated';
    if (v < 100) return 'High';
    return '⚠️ Alert';
  }

  String _tempStatus(double v) {
    if (v < 0) return 'Freezing';
    if (v < 15) return 'Cold';
    if (v < 27) return 'Normal';
    if (v < 35) return 'Warm';
    return '🔥 Hot';
  }

  String _pressureStatus(double v) {
    if (v < 980) return 'Low';
    if (v < 1020) return 'Normal';
    return 'High';
  }
}

class _PacketField {
  final String name;
  final String value;
  final Color color;
  _PacketField(this.name, this.value, this.color);
}
