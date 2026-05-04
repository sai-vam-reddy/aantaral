import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../services/classic_bt_service.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

class BleScreen extends StatefulWidget {
  const BleScreen({super.key});

  @override
  State<BleScreen> createState() => _BleScreenState();
}

class _BleScreenState extends State<BleScreen> with TickerProviderStateMixin {
  late AnimationController _fadeCtrl;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600));
    _fadeCtrl.forward();

    // Start auto-scan for classic BT devices
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ClassicBtService>().startAutoScan();
    });
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final classic = context.watch<ClassicBtService>();

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.bgSurface,
        title: Text(
          'Bluetooth Scanner',
          style: GoogleFonts.orbitron(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: AppTheme.textPrimary),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: AppTheme.primary),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (classic.isConnected)
            TextButton.icon(
              onPressed: classic.disconnect,
              icon: const Icon(Icons.bluetooth_disabled,
                  color: AppTheme.danger, size: 18),
              label: const Text('Disconnect',
                  style: TextStyle(color: AppTheme.danger, fontSize: 12)),
            ),
        ],
      ),
      body: FadeTransition(
        opacity: _fadeCtrl,
        child: _buildClassicTab(classic),
      ),
      floatingActionButton: _buildFab(classic),
    );
  }

  // ── FAB ───────────────────────────────────────────────────────────

  Widget _buildFab(ClassicBtService classic) {
    return FloatingActionButton.extended(
      onPressed: classic.isScanning ? classic.stopScan : classic.startScan,
      backgroundColor: classic.isScanning ? AppTheme.danger : const Color(0xFF00BFA5),
      foregroundColor: Colors.white,
      icon: Icon(classic.isScanning ? Icons.stop : Icons.cable),
      label: Text(
        classic.isScanning ? 'Stop Scan' : 'Scan Serial BT',
        style: GoogleFonts.inter(fontWeight: FontWeight.w700),
      ),
    );
  }

  // ── CLASSIC BT TAB ─────────────────────────────────────────────────

  Widget _buildClassicTab(ClassicBtService classic) {
    final devices = classic.allDevices;

    return Column(
      children: [
        // Status bar
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: AppTheme.sensorCard(
            classic.isConnected ? AppTheme.accent : AppTheme.textMuted,
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: classic.isConnected ? AppTheme.accent : AppTheme.textMuted,
                  boxShadow: classic.isConnected
                      ? [BoxShadow(color: AppTheme.accent.withOpacity(0.5), blurRadius: 8)]
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  classic.statusMessage,
                  style: GoogleFonts.inter(
                      color: AppTheme.textPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),

        // Info hint
        Container(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF00BFA5).withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF00BFA5).withOpacity(0.2)),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline, color: Color(0xFF00BFA5), size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pair your ESP32 SerialBT or HC-05 in Android Bluetooth Settings first, '  
                  'then tap Scan Serial BT or it will appear below automatically.',
                  style: GoogleFonts.inter(
                      color: AppTheme.textSecondary, fontSize: 10.5),
                ),
              ),
            ],
          ),
        ),

        // Live data indicator when connected
        if (classic.isConnected && classic.latestReading != null)
          GestureDetector(
            onTap: () => Navigator.pushNamed(context, '/live'),
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.sensorCard(AppTheme.accent),
              child: Row(
                children: [
                  const Icon(Icons.sensors, color: AppTheme.accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Serial Data Receiving',
                            style: GoogleFonts.inter(
                                color: AppTheme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                        Text(
                          classic.latestReading!.rawPacket ??
                              classic.latestReading!.formattedPacket,
                          style: GoogleFonts.sourceCodePro(
                              color: AppTheme.accent, fontSize: 9),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_ios,
                      color: AppTheme.textMuted, size: 14),
                ],
              ),
            ),
          ),

        const SizedBox(height: 10),

        // Device list
        Expanded(
          child: devices.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.cable, color: AppTheme.textMuted, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        classic.isScanning
                            ? 'Discovering devices...'
                            : 'No paired Serial BT devices found',
                        style: GoogleFonts.inter(
                            color: AppTheme.textMuted, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      if (!classic.isScanning)
                        Text(
                          'Pair your device in Android Bluetooth Settings,\nthen tap "Scan Serial BT"',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                              color: AppTheme.textMuted, fontSize: 11),
                        ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  itemCount: devices.length,
                  itemBuilder: (_, i) => _buildClassicDeviceTile(classic, devices[i]),
                ),
        ),
      ],
    );
  }

  Widget _buildClassicDeviceTile(ClassicBtService classic, BleDevice device) {
    final isConnected = classic.connectedDevice?.id == device.id;
    final color = isConnected ? AppTheme.accent : const Color(0xFF00BFA5);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppTheme.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isConnected ? AppTheme.accent : const Color(0xFF00BFA5).withOpacity(0.3),
          width: isConnected ? 1.5 : 1,
        ),
        boxShadow: isConnected
            ? [BoxShadow(color: AppTheme.accent.withOpacity(0.12), blurRadius: 12)]
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withOpacity(0.12),
                border: Border.all(color: color.withOpacity(0.4)),
              ),
              child: Icon(
                isConnected ? Icons.bluetooth_connected : Icons.cable,
                color: color,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          device.name,
                          style: GoogleFonts.inter(
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'SERIAL',
                          style: TextStyle(
                              color: color, fontSize: 8, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    device.id,
                    style: GoogleFonts.inter(
                        color: AppTheme.textMuted, fontSize: 10),
                  ),
                  if (device.name != device.id)
                    Text(
                      classic.pairedDevices.any((d) => d.id == device.id)
                          ? '🔗 Paired'
                          : '📡 Discovered',
                      style: GoogleFonts.inter(
                          color: color.withOpacity(0.7), fontSize: 9),
                    ),
                ],
              ),
            ),
            // Connect / Disconnect button
            if (isConnected)
              TextButton(
                onPressed: classic.disconnect,
                child: Text('Disconnect',
                    style: TextStyle(
                        color: AppTheme.danger,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              )
            else if (!classic.isConnected && !classic.isConnecting)
              ElevatedButton(
                onPressed: () async {
                  final ok = await classic.connect(device);
                  if (!ok && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('❌ Could not connect to ${device.name}'),
                      backgroundColor: AppTheme.danger,
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ));
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: color,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
                child: Text('Connect',
                    style:
                        GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700)),
              )
            else
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
      ),
    );
  }
}
