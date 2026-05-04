import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/models.dart';
import 'api_service.dart';

/// Manages BLE scanning, connection, sensor data parsing, GPS, and auto-connect.
class BleService extends ChangeNotifier {
  static final BleService _instance = BleService._internal();
  factory BleService() => _instance;
  BleService._internal() {
    _initGps();
  }

  final List<BleDevice> _scannedDevices = [];
  BleDevice? _connectedDevice;
  BluetoothDevice? _btDevice;
  bool _isScanning = false;
  bool _isConnecting = false;
  bool _autoConnectEnabled = true;
  String _statusMessage = 'Ready to scan';
  StreamSubscription? _scanSubscription;
  StreamSubscription? _connectionSubscription;
  StreamSubscription<Position>? _gpsSubscription;
  Timer? _autoUploadTimer;
  Timer? _autoScanTimer;

  // Latest live readings from connected device
  SensorReading? _latestReading;

  // Live GPS from phone
  Position? _phoneGps;

  // Packet counter for DATA: format
  int _packetCount = 0;

  List<BleDevice> get scannedDevices => List.unmodifiable(_scannedDevices);
  BleDevice? get connectedDevice => _connectedDevice;
  bool get isScanning => _isScanning;
  bool get isConnecting => _isConnecting;
  bool get autoConnectEnabled => _autoConnectEnabled;
  String get statusMessage => _statusMessage;
  SensorReading? get latestReading => _latestReading;
  Position? get phoneGps => _phoneGps;

  // ── GPS INIT ──────────────────────────────────────────────────────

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
          distanceFilter: 5, // update every 5 meters
        ),
      ).listen((pos) {
        _phoneGps = pos;
        // Inject phone GPS into latest reading if no BLE GPS
        if (_latestReading != null &&
            (_latestReading!.latitude == null || _latestReading!.latitude == 0)) {
          _latestReading = SensorReading(
            deviceName: _latestReading!.deviceName,
            deviceMac: _latestReading!.deviceMac,
            cpm: _latestReading!.cpm,
            pressure: _latestReading!.pressure,
            temperature: _latestReading!.temperature,
            angle: _latestReading!.angle,
            latitude: pos.latitude,
            longitude: pos.longitude,
            altitude: pos.altitude,
            rssi: _latestReading!.rssi,
            recordedAt: _latestReading!.recordedAt,
          );
        }
        notifyListeners();
      });
    } catch (_) {}
  }

  // ── SCAN ─────────────────────────────────────────────────────────

  Future<void> startScan({bool autoConnect = true}) async {
    if (_isScanning) return;

    // ── Android: request all BLE-related permissions before scanning ──
    // Without BLUETOOTH_SCAN + location being GRANTED, Android 12+ silently
    // returns 0 scan results even though the system BT app can see devices.
    try {
      // Request BT permissions (Android 12+)
      await _requestBlePermissions();
    } catch (_) {}

    _scannedDevices.clear();
    _isScanning = true;
    _statusMessage = 'Scanning for BLE devices...';
    notifyListeners();

    try {
      await _scanSubscription?.cancel();
      _scanSubscription = FlutterBluePlus.scanResults.listen((results) {
        for (final result in results) {
          // Try multiple name sources in priority order:
          // 1. platformName (set by OS from bonding/cache)
          // 2. advName from advertisement data
          // 3. localName from advertisement data
          // 4. Fall back to MAC address (never show "Unknown Device")
          final adv = result.advertisementData;
          final id = result.device.remoteId.str;

          String resolveName() {
            if (result.device.platformName.isNotEmpty) {
              return result.device.platformName;
            }
            if (adv.advName.isNotEmpty) {
              return adv.advName;
            }
            if (adv.localName.isNotEmpty) {
              return adv.localName;
            }
            // Use short MAC as last resort — better than "Unknown Device"
            return id.length >= 8 ? id.substring(id.length - 8) : id;
          }

          final name = resolveName();

          final index = _scannedDevices.indexWhere((d) => d.id == id);
          if (index >= 0) {
            // Always update RSSI
            _scannedDevices[index].rssi = result.rssi;
            // Also update name if we now have a real name (was previously unknown)
            final existing = _scannedDevices[index];
            final hasRealName = result.device.platformName.isNotEmpty ||
                adv.advName.isNotEmpty ||
                adv.localName.isNotEmpty;
            if (hasRealName &&
                (existing.name.isEmpty || existing.name == existing.id ||
                    existing.name.length == 8)) {
              _scannedDevices[index] = BleDevice(
                name: name,
                id: id,
                rssi: result.rssi,
                isConnected: existing.isConnected,
                cpm: existing.cpm,
                pressure: existing.pressure,
                temperature: existing.temperature,
                angle: existing.angle,
                latitude: existing.latitude,
                longitude: existing.longitude,
                altitude: existing.altitude,
              );
            }
          } else {
            _scannedDevices.add(BleDevice(name: name, id: id, rssi: result.rssi));
          }

          // ── AUTO-CONNECT TO ESP DEVICE ────────────────────
          if (autoConnect &&
              _autoConnectEnabled &&
              _connectedDevice == null &&
              !_isConnecting &&
              isEspDevice(name)) {
            _statusMessage = '🔍 ESP device found: $name — auto-connecting...';
            notifyListeners();
            connectToDevice(BleDevice(name: name, id: id, rssi: result.rssi));
          }
        }
        notifyListeners();
      });

      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 30),
        continuousUpdates: true,  // keeps updating RSSI and names as they are broadcast
      );
      _isScanning = false;
      _statusMessage = _connectedDevice != null
          ? 'Connected to ${_connectedDevice!.name}'
          : 'Scan complete. ${_scannedDevices.length} device(s) found.';
    } catch (e) {
      _isScanning = false;
      _statusMessage = 'Scan failed: $e';
    }
    notifyListeners();
  }

  /// Returns true if device name looks like an ESP32 device
  bool isEspDevice(String name) {
    if (name.isEmpty) return false;
    final lower = name.toLowerCase();
    return lower.contains('esp') ||
        lower.contains('antaraal') ||
        lower.contains('sensor') ||
        lower.contains('radiation') ||
        lower.contains('ble_sensor') ||
        lower.contains('bledevice') ||
        lower.contains('ble-server') ||
        lower.contains('nucleo') ||
        lower.contains('arduino') ||
        lower.contains('bt-') ||
        lower.contains('node');
  }

  /// Start periodic auto-scan every 30s when not connected
  void startAutoScan() {
    _autoScanTimer?.cancel();
    _autoScanTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_connectedDevice == null && !_isScanning && !_isConnecting) {
        startScan(autoConnect: true);
      }
    });
    // Run first scan immediately
    startScan(autoConnect: true);
  }

  void stopAutoScan() {
    _autoScanTimer?.cancel();
    _autoScanTimer = null;
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    _isScanning = false;
    notifyListeners();
  }

  /// Request all BLE + location permissions required for a full scan.
  /// On Android 12+, BLUETOOTH_SCAN without location permission or with
  /// neverForLocation flag will silently hide devices that don't broadcast
  /// a service UUID (e.g. default ESP32 BLE servers).
  Future<void> _requestBlePermissions() async {
    try {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.location,
      ].request();
      debugPrint('[BLE] Permission results: $statuses');
    } catch (e) {
      debugPrint('[BLE] Permission request failed: $e');
    }
  }

  void setAutoConnect(bool value) {
    _autoConnectEnabled = value;
    if (value && _connectedDevice == null) {
      startScan(autoConnect: true);
    }
    notifyListeners();
  }

  // ── CONNECT ───────────────────────────────────────────────────────

  Future<bool> connectToDevice(BleDevice device) async {
    if (_isConnecting || _connectedDevice != null) return false;
    _isConnecting = true;
    _statusMessage = 'Connecting to ${device.name}...';
    notifyListeners();

    try {
      BluetoothDevice? target;
      final scanState = FlutterBluePlus.lastScanResults;
      for (final r in scanState) {
        if (r.device.remoteId.str == device.id) {
          target = r.device;
          break;
        }
      }

      if (target == null) {
        _isConnecting = false;
        _statusMessage = 'Device not found. Rescanning...';
        notifyListeners();
        return false;
      }

      _btDevice = target;
      await target.connect(timeout: const Duration(seconds: 12));

      // After connecting, refresh name from OS (platform name is most reliable post-connect)
      final platformName = target.platformName;
      final resolvedName = platformName.isNotEmpty ? platformName : device.name;
      _connectedDevice = BleDevice(
        name: resolvedName,
        id: device.id,
        rssi: device.rssi,
        isConnected: true,
      );
      _isConnecting = false;
      _statusMessage = '✅ Connected to $resolvedName';

      await _discoverServices();
      _startAutoUpload();

      _connectionSubscription = target.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _onDisconnected(device);
        }
      });

      notifyListeners();
      return true;
    } catch (e) {
      _isConnecting = false;
      _statusMessage = 'Connection failed: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> disconnect() async {
    _autoUploadTimer?.cancel();
    await _btDevice?.disconnect();
    _connectedDevice?.isConnected = false;
    _connectedDevice = null;
    _btDevice = null;
    _statusMessage = 'Disconnected';
    notifyListeners();
  }

  void _onDisconnected(BleDevice device) {
    _autoUploadTimer?.cancel();
    device.isConnected = false;
    _connectedDevice = null;
    _btDevice = null;
    _statusMessage = '⚠️ ${device.name} disconnected — rescanning...';
    notifyListeners();

    // Auto-reconnect after 5s
    if (_autoConnectEnabled) {
      Future.delayed(const Duration(seconds: 5), () {
        if (_connectedDevice == null && !_isConnecting) {
          startScan(autoConnect: true);
        }
      });
    }
  }

  // ── GATT SERVICE DISCOVERY ────────────────────────────────────────

  Future<void> _discoverServices() async {
    if (_btDevice == null) return;
    try {
      final services = await _btDevice!.discoverServices();
      for (final service in services) {
        for (final char in service.characteristics) {
          final props = char.properties;
          if (props.notify || props.indicate) {
            await char.setNotifyValue(true);
            char.onValueReceived.listen((value) => _parseCharacteristic(char.uuid.str, value));
          }
          if (props.read) {
            try {
              final value = await char.read();
              _parseCharacteristic(char.uuid.str, value);
            } catch (_) {}
          }
        }
      }
    } catch (e) {
      _statusMessage = 'Service discovery failed: $e';
    }
  }

  /// Parse BLE characteristic values from ESP32 sensor firmware.
  /// Standard GATT + custom UUIDs for CPM, angle, GPS.
  void _parseCharacteristic(String uuid, List<int> value) {
    if (value.isEmpty) return;
    final uuidLower = uuid.toLowerCase();

    // Temperature: GATT 0x2A6E or custom 'temp'
    if (uuidLower.contains('2a6e') || uuidLower.contains('temp')) {
      if (value.length >= 2) {
        final raw = (value[1] << 8) | value[0];
        _connectedDevice?.temperature = raw / 100.0;
      }
    }
    // Pressure: GATT 0x2A6D or custom 'pres'
    else if (uuidLower.contains('2a6d') || uuidLower.contains('pres')) {
      if (value.length >= 4) {
        final raw = (value[3] << 24) | (value[2] << 16) | (value[1] << 8) | value[0];
        _connectedDevice?.pressure = raw / 10.0;
      }
    }
    // CPM (radiation): custom UUID containing 'cpm'
    else if (uuidLower.contains('cpm') || uuidLower.contains('radiat')) {
      if (value.length >= 2) {
        final raw = (value[1] << 8) | value[0];
        _connectedDevice?.cpm = raw.toDouble();
      }
    }
    // Angle: custom UUID containing 'angle', 'gyro', 'tilt'
    else if (uuidLower.contains('angle') || uuidLower.contains('gyro') || uuidLower.contains('tilt')) {
      if (value.length >= 2) {
        final raw = (value[1] << 8) | value[0];
        _connectedDevice?.angle = raw / 10.0;
      }
    }
    // GPS Location: GATT 0x2A67 or custom 'gps','loc','lati'
    else if (uuidLower.contains('2a67') || uuidLower.contains('gps') ||
        uuidLower.contains('lati') || uuidLower.contains('location')) {
      if (value.length >= 8) {
        final lat = _bytesToDouble(value.sublist(0, 4));
        final lon = _bytesToDouble(value.sublist(4, 8));
        _connectedDevice?.latitude = lat;
        _connectedDevice?.longitude = lon;
        if (value.length >= 12) {
          _connectedDevice?.altitude = _bytesToDouble(value.sublist(8, 12));
        }
      }
    }
    // JSON fallback or Raw String — ESP32 may send JSON string or CSV
    else if (value.length >= 2) {
      try {
        final str = String.fromCharCodes(value).trim();
        if (str.startsWith('DATA:')) {
          _parseDataPacket(str);
        } else if (str.contains('{')) {
          _parseJsonPayload(str);
        } else if (str.isNotEmpty) {
          // If it's a number, try to guess what it is (e.g. if we only get one value)
          final val = double.tryParse(str);
          if (val != null) {
             // If we don't know what it is, put it in CPM as a fallback
             if (_connectedDevice?.cpm == null) _connectedDevice?.cpm = val;
          }
        }
      } catch (_) {}
    }

    _buildLatestReading();
    notifyListeners();
  }

  /// Parse DATA: packet format from ESP32.
  /// Format: DATA:[packet#]:[CPM]:[angle]:[temp]:[pressure]:[lat,lon]: maplink
  /// Example: DATA:42:15.2:45.0:22.1:1013.0:17.385044,78.486671: https://maps.google.com/...
  void _parseDataPacket(String raw) {
    try {
      // Remove 'DATA:' prefix
      final body = raw.substring(5); // skip 'DATA:'
      // Split by ':' but be careful — the maplink URL contains '://'
      // Strategy: split max 6 parts on ':'
      final parts = body.split(':');
      if (parts.length < 6) return;

      final pktNum = int.tryParse(parts[0].trim());
      final cpm = double.tryParse(parts[1].trim());
      final angle = double.tryParse(parts[2].trim());
      final temp = double.tryParse(parts[3].trim());
      final pressure = double.tryParse(parts[4].trim());

      // parts[5] could be "lat,lon" or "lat,lon: maplink" depending on split
      // Join remaining parts to get the lat,lon part and optional maplink
      final rest = parts.sublist(5).join(':').trim();
      double? lat, lon;
      if (rest.contains(',')) {
        final latlon = rest.split(',');
        lat = double.tryParse(latlon[0].trim());
        // lon might contain extra map link text after space
        final lonPart = latlon.length > 1 ? latlon[1].split(' ').first.trim() : '';
        lon = double.tryParse(lonPart);
      }

      if (_connectedDevice != null) {
        if (cpm != null) _connectedDevice!.cpm = cpm;
        if (angle != null) _connectedDevice!.angle = angle;
        if (temp != null) _connectedDevice!.temperature = temp;
        if (pressure != null) _connectedDevice!.pressure = pressure;
        if (lat != null) _connectedDevice!.latitude = lat;
        if (lon != null) _connectedDevice!.longitude = lon;
      }
      // Store packet number and raw string for display
      _lastPacketNumber = pktNum;
      _lastRawPacket = raw;
    } catch (_) {}
  }

  int? _lastPacketNumber;
  String? _lastRawPacket;

  /// Parse JSON payload from ESP32 (e.g. {"cpm":15.2,"temp":22.1,"pres":1013,"angle":45.0,"lat":17.38,"lon":78.48})
  void _parseJsonPayload(String json) {
    try {
      num? extract(String key) {
        final pattern = RegExp('"$key"\\s*:\\s*([\\d.eE+-]+)');
        final m = pattern.firstMatch(json);
        return m != null ? num.tryParse(m.group(1)!) : null;
      }

      _connectedDevice?.cpm = extract('cpm')?.toDouble() ?? _connectedDevice?.cpm;
      _connectedDevice?.temperature = extract('temp')?.toDouble() ?? _connectedDevice?.temperature;
      _connectedDevice?.pressure = extract('pres')?.toDouble() ?? _connectedDevice?.pressure;
      _connectedDevice?.angle = extract('angle')?.toDouble() ?? _connectedDevice?.angle;
      _connectedDevice?.latitude = extract('lat')?.toDouble() ?? _connectedDevice?.latitude;
      _connectedDevice?.longitude = extract('lon')?.toDouble() ?? _connectedDevice?.longitude;
      _connectedDevice?.altitude = extract('alt')?.toDouble() ?? _connectedDevice?.altitude;
    } catch (_) {}
  }

  void _buildLatestReading() {
    if (_connectedDevice == null) return;
    // Use phone GPS if device has no GPS
    final lat = (_connectedDevice!.latitude != null && _connectedDevice!.latitude != 0)
        ? _connectedDevice!.latitude
        : _phoneGps?.latitude;
    final lon = (_connectedDevice!.longitude != null && _connectedDevice!.longitude != 0)
        ? _connectedDevice!.longitude
        : _phoneGps?.longitude;
    final alt = _connectedDevice!.altitude ?? _phoneGps?.altitude;

    // Auto-increment packet counter if no packet number from device
    if (_lastPacketNumber == null) _packetCount++;

    _latestReading = SensorReading(
      deviceName: _connectedDevice!.name,
      deviceMac: _connectedDevice!.id,
      cpm: _connectedDevice!.cpm,
      pressure: _connectedDevice!.pressure,
      temperature: _connectedDevice!.temperature,
      angle: _connectedDevice!.angle,
      latitude: lat,
      longitude: lon,
      altitude: alt,
      rssi: _connectedDevice!.rssi,
      recordedAt: DateTime.now(),
      packetNumber: _lastPacketNumber ?? _packetCount,
      rawPacket: _lastRawPacket,
    );
    // Reset last packet info after building
    _lastPacketNumber = null;
    _lastRawPacket = null;
  }

  double _bytesToDouble(List<int> bytes) {
    if (bytes.length < 4) return 0;
    final val = (bytes[3] << 24) | (bytes[2] << 16) | (bytes[1] << 8) | bytes[0];
    return val / 1e7;
  }

  // ── AUTO UPLOAD ───────────────────────────────────────────────────

  void _startAutoUpload() {
    _autoUploadTimer?.cancel();
    _autoUploadTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (_latestReading != null) {
        await ApiService.postReading(_latestReading!);
      }
    });
  }

  Future<bool> uploadCurrentReading() async {
    if (_latestReading == null) return false;
    return await ApiService.postReading(_latestReading!);
  }

  // ── SIMULATE DATA ─────────────────────────────────────────────────

  void simulateData() {
    final rng = Random();
    if (_connectedDevice == null) {
      _connectedDevice = BleDevice(
        name: 'ESP32-Sensor (Sim)',
        id: 'AA:BB:CC:DD:EE:FF',
        rssi: -60,
        isConnected: true,
      );
    }
    _connectedDevice!.cpm = 10 + rng.nextDouble() * 40;
    _connectedDevice!.pressure = 1013 + rng.nextDouble() * 20 - 10;
    _connectedDevice!.temperature = 20 + rng.nextDouble() * 15;
    _connectedDevice!.angle = rng.nextDouble() * 360;

    // Use real phone GPS if available, otherwise fake
    final lat = _phoneGps?.latitude ?? (17.3850 + rng.nextDouble() * 0.01);
    final lon = _phoneGps?.longitude ?? (78.4867 + rng.nextDouble() * 0.01);
    _connectedDevice!.latitude = lat;
    _connectedDevice!.longitude = lon;
    _connectedDevice!.altitude = _phoneGps?.altitude ?? (500 + rng.nextDouble() * 50);

    // Simulate the DATA: packet string (like ESP32 would send)
    _packetCount++;
    final cpm = _connectedDevice!.cpm!.toStringAsFixed(1);
    final angle = _connectedDevice!.angle!.toStringAsFixed(1);
    final temp = _connectedDevice!.temperature!.toStringAsFixed(1);
    final pres = _connectedDevice!.pressure!.toStringAsFixed(1);
    final latS = lat.toStringAsFixed(6);
    final lonS = lon.toStringAsFixed(6);
    final mapLink = 'https://maps.google.com/?q=$latS,$lonS';
    _lastRawPacket = 'DATA:$_packetCount:$cpm:$angle:$temp:$pres:$latS,$lonS: $mapLink';
    _lastPacketNumber = _packetCount;

    _buildLatestReading();
    notifyListeners();
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _connectionSubscription?.cancel();
    _autoUploadTimer?.cancel();
    _autoScanTimer?.cancel();
    _gpsSubscription?.cancel();
    super.dispose();
  }
}
