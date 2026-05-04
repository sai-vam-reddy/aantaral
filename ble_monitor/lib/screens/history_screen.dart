import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<dynamic> _snapshots = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() { _loading = true; });
    final data = await ApiService.getDashboardHistory();
    setState(() {
      _snapshots = data;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.bgSurface,
        title: const Text('Saved Snapshots'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: AppTheme.primary),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppTheme.primary),
            onPressed: _loadHistory,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
          : _snapshots.isEmpty
              ? _buildEmpty()
              : RefreshIndicator(
                  onRefresh: _loadHistory,
                  color: AppTheme.primary,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _snapshots.length,
                    itemBuilder: (_, i) => _buildSnapshotCard(_snapshots[i]),
                  ),
                ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.history_toggle_off, color: AppTheme.textMuted, size: 64),
          const SizedBox(height: 16),
          Text('No Snapshots Yet',
              style: GoogleFonts.inter(color: AppTheme.textMuted, fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(
            'Go to Dashboard and tap 📌 to save a snapshot\nfor later review.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: AppTheme.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildSnapshotCard(Map<String, dynamic> snap) {
    final computedAt = snap['computed_at'] != null
        ? DateFormat('MMM d yyyy, HH:mm').format(DateTime.parse(snap['computed_at']).toLocal())
        : 'Unknown';
    final wStart = snap['window_start'] != null
        ? DateFormat('HH:mm').format(DateTime.parse(snap['window_start']).toLocal())
        : '--';
    final wEnd = snap['window_end'] != null
        ? DateFormat('HH:mm').format(DateTime.parse(snap['window_end']).toLocal())
        : '--';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: AppTheme.glassCard(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Icon(Icons.bookmark, color: AppTheme.primary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(computedAt,
                    style: GoogleFonts.inter(
                        color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('$wStart → $wEnd',
                    style: TextStyle(color: AppTheme.primary, fontSize: 10)),
              ),
            ],
          ),
          const Divider(color: Color(0xFF1E3A5F), height: 20),
          // Values grid
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _snapChip('☢️ CPM', snap['peak_cpm'], 'cpm', AppTheme.colorCpm),
              _snapChip('💨 Pressure', snap['peak_pressure'], 'hPa', AppTheme.colorPressure),
              _snapChip('🌡️ Temp', snap['peak_temperature'], '°C', AppTheme.colorTemp),
              _snapChip('📐 Angle', snap['peak_angle'], '°', AppTheme.colorAngle),
            ],
          ),
          if (snap['peak_latitude'] != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.location_on, color: AppTheme.colorGps, size: 14),
                const SizedBox(width: 4),
                Text(
                  'GPS: ${(snap['peak_latitude'] as num).toStringAsFixed(5)}, ${(snap['peak_longitude'] as num).toStringAsFixed(5)}',
                  style: const TextStyle(color: AppTheme.colorGps, fontSize: 11),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _snapChip(String label, dynamic value, String unit, Color color) {
    final display = value != null
        ? '${(value as num).toStringAsFixed(1)} $unit'
        : '--';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w600)),
          Text(display,
              style: GoogleFonts.orbitron(
                  color: AppTheme.textPrimary, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
