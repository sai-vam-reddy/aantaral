import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluetooth_classic/bluetooth_classic.dart';
import 'package:bluetooth_classic/models/device.dart' as classic;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:math' as math;
import '../models/models.dart';
import 'api_service.dart';

/// Serial Port Profile UUID (standard SPP / RFCOMM)
const String _kSppUuid = '00001101-0000-1000-8000-00805f9b34fb';

/// Wraps a classic BT device so it fits into the existing [BleDevice] model
/// used throughout the UI (name, id/MAC, rssi placeholder).
extension ClassicDeviceToBle on classic.Device {
  BleDevice toBleDevice() => BleDevice(
        name: name ?? address,
        id: address,
        rssi: -60, // Classic BT has no RSSI during pairing phase
        isClassic: true,
      );
}

/// Manages Classic Bluetooth Serial (SPP) connections.
/// Mirrors the interface used by [BleService] so the UI can treat both
/// connection types the same way.
class ClassicBtService extends ChangeNotifier {
  static final ClassicBtService _instance = ClassicBtService._internal();
  factory ClassicBtService() => _instance;
  ClassicBtService._internal() {
    _initGps();
  }

  final _bt = BluetoothClassic();

  List<BleDevice> _pairedDevices = [];
  List<BleDevice> _scannedDevices = [];
  BleDevice? _connectedDevice;

  bool _isScanning = false;
  bool _isConnecting = false;
  String _statusMessage = 'Classic BT ready';
  SensorReading? _latestReading;
  Position? _phoneGps;

  // accumulate partial data between packets
  String _buffer = '';
  int _packetCount = 0;
  bool _isInitializing = false;
  bool _initialized = false;

  StreamSubscription? _dataSub;
  StreamSubscription? _statusSub;
  StreamSubscription<Position>? _gpsSubscription;

  // ── Getters ──────────────────────────────────────────────────────────
  List<BleDevice> get pairedDevices => List.unmodifiable(_pairedDevices);
  List<BleDevice> get scannedDevices => List.unmodifiable(_scannedDevices);

  /// Combined list: paired first, then discovered-but-not-yet-paired
  List<BleDevice> get allDevices {
    final ids = _pairedDevices.map((d) => d.id).toSet();
    final extras = _scannedDevices.where((d) => !ids.contains(d.id)).toList();
    return [..._pairedDevices, ...extras];
  }

  BleDevice? get connectedDevice => _connectedDevice;
  bool get isScanning => _isScanning;
  bool get isConnecting => _isConnecting;
  bool get isConnected => _connectedDevice != null;
  String get statusMessage => _statusMessage;
  SensorReading? get latestReading => _latestReading;
  Position? get phoneGps => _phoneGps;

  // ── Permissions & Init ───────────────────────────────────────────────

  Future<bool> initPermissions() async {
    if (_initialized) return true;
    if (_isInitializing) return false;
    
    _isInitializing = true;
    try {
      debugPrint('[ClassicBT] Explicitly requesting permissions via permission_handler...');
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.location,
      ].request();
      
      debugPrint('[ClassicBT] Permission results: $statuses');

      // Even if some results are 'denied', we still call plugin's init 
      // as it might handle legacy permissions better.
      await _bt.initPermissions();
      
      _initialized = true;
      _isInitializing = false;
      return true;
    } catch (e) {
      _isInitializing = false;
      debugPrint('[ClassicBT] Permission init failed: $e');
      return false;
    }
  }

  Future<void> _initGps() async {
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever) return;

      _gpsSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen((pos) {
        _phoneGps = pos;
        // Inject phone GPS into latest reading if no Serial GPS
        if (_latestReading != null &&
            (_latestReading!.latitude == null || _latestReading!.latitude == 0)) {
          _buildLatestReading(_latestReading!.rawPacket);
        }
        notifyListeners();
      });
    } catch (_) {}
  }

  // ── Paired devices ───────────────────────────────────────────────────

  Future<void> loadPairedDevices() async {
    try {
      final ok = await initPermissions();
      if (!ok) return;
      
      final devices = await _bt.getPairedDevices();
      _pairedDevices = devices.map((d) => d.toBleDevice()).toList();
      notifyListeners();
    } catch (e) {
      debugPrint('[ClassicBT] getPairedDevices error: $e');
    }
  }

  // ── Scan ──────────────────────────────────────────────────────────────

  Future<void> startScan() async {
    if (_isScanning) return;
    _isScanning = true;
    _scannedDevices.clear();
    _statusMessage = 'Scanning for Classic BT devices...';
    notifyListeners();

    try {
      final ok = await initPermissions();
      if (!ok) {
        _isScanning = false;
        _statusMessage = 'Permissions not granted';
        notifyListeners();
        return;
      }

      _bt.onDeviceDiscovered().listen((device) {
        final bd = device.toBleDevice();
        if (!_scannedDevices.any((d) => d.id == bd.id)) {
          _scannedDevices.add(bd);
          notifyListeners();
        }
      });
      await _bt.startScan();

      // Classic BT scan takes ~12s then stops automatically
      await Future.delayed(const Duration(seconds: 12));
      await stopScan();
    } catch (e) {
      _isScanning = false;
      _statusMessage = 'Scan error: $e';
      notifyListeners();
    }
  }

  Future<void> stopScan() async {
    try {
      await _bt.stopScan();
    } catch (_) {}
    _isScanning = false;
    _statusMessage = 'Scan complete. ${allDevices.length} device(s) found.';
    notifyListeners();
  }

  void startAutoScan() {
    // For classic, we just load paired devices periodically or on start
    loadPairedDevices();
  }

  // ── Connect / Disconnect ─────────────────────────────────────────────

  Future<bool> connect(BleDevice device) async {
    if (_isConnecting || _connectedDevice != null) return false;
    _isConnecting = true;
    _statusMessage = 'Connecting to ${device.name}...';
    notifyListeners();

    try {
      await _bt.connect(device.id, _kSppUuid);
      _connectedDevice = BleDevice(
        name: device.name,
        id: device.id,
        rssi: -60,
        isConnected: true,
        isClassic: true,
      );
      _isConnecting = false;
      _statusMessage = '✅ Serial connected to ${device.name}';
      notifyListeners();

      // Start listening for data
      _dataSub = _bt.onDeviceDataReceived().listen(
        _onData,
        onError: (e) {
          debugPrint('[ClassicBT] Data error: $e');
          disconnect();
        },
        onDone: () => disconnect(),
      );

      // Listen for connection status changes (unexpected disconnects)
      _statusSub = _bt.onDeviceStatusChanged().listen((event) {
        debugPrint('[ClassicBT] Status changed: $event');
        if (event == 0) {
          // bluetooth_classic uses 0 for disconnected, 1 for connected, etc.
          if (_connectedDevice != null) {
            debugPrint('[ClassicBT] Device disconnected via status stream');
            disconnect();
          }
        }
      });

      return true;
    } catch (e) {
      _isConnecting = false;
      _statusMessage = '❌ Connect failed: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> disconnect() async {
    await _dataSub?.cancel();
    _dataSub = null;
    await _statusSub?.cancel();
    _statusSub = null;
    try {
      await _bt.disconnect();
    } catch (_) {}
    _connectedDevice = null;
    _buffer = '';
    _statusMessage = 'Disconnected';
    notifyListeners();
  }

  // ── Data parsing ──────────────────────────────────────────────────────

  void _onData(Uint8List data) {
    if (data.isEmpty) return;
    final chunk = utf8.decode(data, allowMalformed: true);
    debugPrint('[ClassicBT] Raw chunk: $chunk');
    _buffer += chunk;

    // Use a robust regex to split by any combination of \r and \n
    final lines = _buffer.split(RegExp(r'[\r\n]+'));
    
    // If the buffer doesn't end with a newline, the last part is incomplete
    bool endsWithNewline = _buffer.endsWith('\n') || _buffer.endsWith('\r');
    
    if (endsWithNewline) {
      _buffer = '';
      for (var line in lines) {
        if (line.trim().isNotEmpty) _processLine(line.trim());
      }
    } else if (lines.length > 1) {
      // The last element is a partial packet, keep it in buffer
      _buffer = lines.last;
      // Process all complete lines before the partial one
      for (int i = 0; i < lines.length - 1; i++) {
        final line = lines[i].trim();
        if (line.isNotEmpty) _processLine(line);
      }
    } else if (_buffer.startsWith('DATA:') && _buffer.contains(': http')) {
      // Fallback for complete packets without trailing newline
      _processLine(_buffer.trim());
      _buffer = '';
    }
  }

  void _processLine(String line) {
    debugPrint('[ClassicBT] Processing line: >>>$line<<<');
    final upperLine = line.toUpperCase();

    if (upperLine.startsWith('DATA:')) {
      debugPrint('[ClassicBT] Matches DATA: prefix');
      _parseDataPacket(line);
    } else if (line.startsWith('{') && line.endsWith('}')) {
      // Try JSON fallback
      try {
        final j = jsonDecode(line) as Map<String, dynamic>;
        _buildReadingFromJson(j);
      } catch (e) {
        debugPrint('[ClassicBT] JSON parse error: $e');
      }
    } else if (line.contains(',')) {
      // Try CSV fallback: CPM,Angle,Temp,Pressure,Lat,Lon
      debugPrint('[ClassicBT] Trying CSV fallback');
      final parts = line.split(',');
      if (parts.length >= 1) {
        try {
          _cpm = double.tryParse(parts[0].trim());
          if (parts.length >= 2) _angle = double.tryParse(parts[1].trim());
          if (parts.length >= 3) _temp = double.tryParse(parts[2].trim());
          if (parts.length >= 4) _pressure = double.tryParse(parts[3].trim());
          if (parts.length >= 6) {
            _lat = double.tryParse(parts[4].trim());
            _lon = double.tryParse(parts[5].trim());
          }
          _buildLatestReading(line);
        } catch (e) {
          debugPrint('[ClassicBT] CSV parse error: $e');
        }
      }
    } else {
      // raw plain number — try to extract CPM
      final n = double.tryParse(line);
      if (n != null) {
        _cpm = n;
        _buildLatestReading(line);
      }
    }
  }

  // Parsed values
  int? _lastPacketNumber;
  String? _lastRawPacket;
  double? _cpm, _angle, _temp, _pressure, _lat, _lon;

  void _parseDataPacket(String raw) {
    // Format: DATA:[pkt#]:[CPM]:[angle]:[temp]:[pressure]:[lat,lon]: maplink
    try {
      final withoutPrefix = raw.substring(5); // remove 'DATA:'
      final parts = withoutPrefix.split(':');
      if (parts.isEmpty) return;

      _lastRawPacket = raw;
      
      // Attempt to parse each part if it exists
      if (parts.length > 0) _lastPacketNumber = int.tryParse(parts[0].trim());
      if (parts.length > 1) _cpm = double.tryParse(parts[1].trim());
      if (parts.length > 2) _angle = double.tryParse(parts[2].trim());
      if (parts.length > 3) _temp = double.tryParse(parts[3].trim());
      if (parts.length > 4) _pressure = double.tryParse(parts[4].trim());

      if (parts.length > 5) {
        final latlon = parts[5].trim();
        final ll = latlon.split(',');
        if (ll.length == 2) {
          _lat = double.tryParse(ll[0].trim());
          _lon = double.tryParse(ll[1].trim());
        }
      }

      _buildLatestReading(raw);
    } catch (e) {
      debugPrint('[ClassicBT] Parse error: $e on "$raw"');
    }
  }

  void _buildReadingFromJson(Map<String, dynamic> j) {
    _cpm = _toDouble(j['cpm'] ?? j['radiation']);
    _angle = _toDouble(j['angle'] ?? j['tilt']);
    _temp = _toDouble(j['temperature'] ?? j['temp']);
    _pressure = _toDouble(j['pressure']);
    _lat = _toDouble(j['latitude'] ?? j['lat']);
    _lon = _toDouble(j['longitude'] ?? j['lon']);
    _buildLatestReading(null);
  }

  DateTime? _lastUploadTime;

  void _buildLatestReading(String? raw) {
    debugPrint('[ClassicBT] _buildLatestReading called. Device: ${_connectedDevice?.name}');
    if (_connectedDevice == null) {
      debugPrint('[ClassicBT] Skipping: No connected device');
      return;
    }
    if (_lastPacketNumber == null) _packetCount++;

    final lat = (_lat != null && _lat != 0) ? _lat : _phoneGps?.latitude;
    final lon = (_lon != null && _lon != 0) ? _lon : _phoneGps?.longitude;

    final now = DateTime.now();
    _latestReading = SensorReading(
      deviceName: _connectedDevice!.name,
      deviceMac: _connectedDevice!.id,
      cpm: _cpm,
      angle: _angle,
      temperature: _temp,
      pressure: _pressure,
      latitude: lat,
      longitude: lon,
      rssi: _connectedDevice!.rssi,
      recordedAt: now,
      packetNumber: _lastPacketNumber ?? _packetCount,
      rawPacket: raw ?? _lastRawPacket,
    );

    debugPrint('[ClassicBT] New Reading: CPM=${_latestReading?.cpm}, Pkt=${_latestReading?.packetNumber}');

    _lastPacketNumber = null;
    _lastRawPacket = null;
    notifyListeners();

    // --- Automatic Background Upload ---
    final timeDiff = _lastUploadTime == null ? 999 : now.difference(_lastUploadTime!).inSeconds;
    debugPrint('[ClassicBT] Time since last upload: $timeDiff sec');

    if (_lastUploadTime == null || timeDiff >= 5) {
      _lastUploadTime = now;
      debugPrint('[ClassicBT] >>> TRIGGERING AUTO-UPLOAD packet #${_latestReading!.packetNumber}...');
      ApiService.postReading(_latestReading!).then((ok) {
        debugPrint('[ClassicBT] Upload Result: $ok');
      }).catchError((e) {
        debugPrint('[ClassicBT] Upload Error Catch: $e');
      });
    }
  }

  void setPhoneGps(Position pos) {
    _phoneGps = pos;
  }

  static double? _toDouble(dynamic val) {
    if (val == null) return null;
    if (val is double) return val;
    if (val is int) return val.toDouble();
    return double.tryParse(val.toString());
  }

  // ── UPLOAD ──────────────────────────────────────────────────────────

  Future<bool> uploadCurrentReading() async {
    if (_latestReading == null) return false;
    return await ApiService.postReading(_latestReading!);
  }

  // ── SIMULATION ──────────────────────────────────────────────────────

  void simulateData() {
    final rng = math.Random();
    if (_connectedDevice == null) {
      _connectedDevice = BleDevice(
        name: 'ESP32-Serial (Sim)',
        id: 'AA:BB:CC:DD:EE:FF',
        rssi: -60,
        isConnected: true,
        isClassic: true,
      );
    }
    _cpm = 10 + rng.nextDouble() * 40;
    _pressure = 1013 + rng.nextDouble() * 20 - 10;
    _temp = 20 + rng.nextDouble() * 15;
    _angle = rng.nextDouble() * 360;

    // Use GPS if available
    final lat = _phoneGps?.latitude ?? (17.3850 + rng.nextDouble() * 0.01);
    final lon = _phoneGps?.longitude ?? (78.4867 + rng.nextDouble() * 0.01);
    _lat = lat;
    _lon = lon;

    _packetCount++;
    final latS = lat.toStringAsFixed(6);
    final lonS = lon.toStringAsFixed(6);
    final mapLink = 'https://maps.google.com/?q=$latS,$lonS';
    final raw = 'DATA:$_packetCount:${_cpm!.toStringAsFixed(1)}:${_angle!.toStringAsFixed(1)}:${_temp!.toStringAsFixed(1)}:${_pressure!.toStringAsFixed(1)}:$latS,$lonS: $mapLink';
    
    _buildLatestReading(raw);
  }

  @override
  void dispose() {
    _dataSub?.cancel();
    _statusSub?.cancel();
    _gpsSubscription?.cancel();
    super.dispose();
  }
}
