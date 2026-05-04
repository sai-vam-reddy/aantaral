/// Data models for API responses

class UserModel {
  final int id;
  final String username;
  final String email;
  final String firstName;
  final String lastName;
  final String role;

  UserModel({
    required this.id,
    required this.username,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.role,
  });

  String get displayName =>
      (firstName.isNotEmpty || lastName.isNotEmpty) ? '$firstName $lastName'.trim() : username;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final profile = json['profile'] as Map<String, dynamic>?;
    return UserModel(
      id: json['id'] ?? 0,
      username: json['username'] ?? '',
      email: json['email'] ?? '',
      firstName: json['first_name'] ?? '',
      lastName: json['last_name'] ?? '',
      role: profile?['role'] ?? json['role'] ?? 'user',
    );
  }
}

class SensorReading {
  final int? id;
  final String? deviceName;
  final String? deviceMac;
  final double? cpm;
  final double? pressure;
  final double? temperature;
  final double? angle;
  final double? latitude;
  final double? longitude;
  final double? altitude;
  final int? rssi;
  final DateTime? recordedAt;
  // DATA: packet extras
  final int? packetNumber;
  final String? rawPacket;

  SensorReading({
    this.id,
    this.deviceName,
    this.deviceMac,
    this.cpm,
    this.pressure,
    this.temperature,
    this.angle,
    this.latitude,
    this.longitude,
    this.altitude,
    this.rssi,
    this.recordedAt,
    this.packetNumber,
    this.rawPacket,
  });

  /// Google Maps link for lat/lon
  String? get mapLink {
    if (latitude == null || longitude == null) return null;
    return 'https://maps.google.com/?q=${latitude!.toStringAsFixed(6)},${longitude!.toStringAsFixed(6)}';
  }

  /// Formatted string matching the DATA: packet format
  String get formattedPacket {
    final pkt = packetNumber ?? 0;
    final c = cpm?.toStringAsFixed(1) ?? '--';
    final a = angle?.toStringAsFixed(1) ?? '--';
    final t = temperature?.toStringAsFixed(1) ?? '--';
    final p = pressure?.toStringAsFixed(1) ?? '--';
    final lat = latitude?.toStringAsFixed(6) ?? '--';
    final lon = longitude?.toStringAsFixed(6) ?? '--';
    final link = mapLink ?? 'N/A';
    return 'DATA:$pkt:$c:$a:$t:$p:$lat,$lon: $link';
  }

  factory SensorReading.fromJson(Map<String, dynamic> json) {
    return SensorReading(
      id: json['id'],
      deviceName: json['device_name'],
      deviceMac: json['device_mac'],
      cpm: _toDouble(json['cpm']),
      pressure: _toDouble(json['pressure']),
      temperature: _toDouble(json['temperature']),
      angle: _toDouble(json['angle']),
      latitude: _toDouble(json['latitude']),
      longitude: _toDouble(json['longitude']),
      altitude: _toDouble(json['altitude']),
      rssi: json['rssi'],
      recordedAt: json['recorded_at'] != null ? DateTime.tryParse(json['recorded_at']) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'device_name': deviceName,
        'device_mac': deviceMac,
        'cpm': cpm,
        'pressure': pressure,
        'temperature': temperature,
        'angle': angle,
        'latitude': latitude,
        'longitude': longitude,
        'altitude': altitude,
        'rssi': rssi,
        'recorded_at': recordedAt?.toIso8601String(),
      };

  static double? _toDouble(dynamic val) {
    if (val == null) return null;
    if (val is double) return val;
    if (val is int) return val.toDouble();
    return double.tryParse(val.toString());
  }
}

class DashboardPeaks {
  final double? peakCpm;
  final double? peakPressure;
  final double? peakTemperature;
  final double? peakAngle;
  final double? peakLatitude;
  final double? peakLongitude;
  final double? peakAltitude;
  final int totalReadings;
  final DateTime? windowStart;
  final DateTime? windowEnd;
  final SensorReading? latestReading;

  DashboardPeaks({
    this.peakCpm,
    this.peakPressure,
    this.peakTemperature,
    this.peakAngle,
    this.peakLatitude,
    this.peakLongitude,
    this.peakAltitude,
    required this.totalReadings,
    this.windowStart,
    this.windowEnd,
    this.latestReading,
  });

  factory DashboardPeaks.fromJson(Map<String, dynamic> json) {
    return DashboardPeaks(
      peakCpm: _toDouble(json['peak_cpm']),
      peakPressure: _toDouble(json['peak_pressure']),
      peakTemperature: _toDouble(json['peak_temperature']),
      peakAngle: _toDouble(json['peak_angle']),
      peakLatitude: _toDouble(json['peak_latitude']),
      peakLongitude: _toDouble(json['peak_longitude']),
      peakAltitude: _toDouble(json['peak_altitude']),
      totalReadings: json['total_readings'] ?? 0,
      windowStart: json['window_start'] != null ? DateTime.tryParse(json['window_start']) : null,
      windowEnd: json['window_end'] != null ? DateTime.tryParse(json['window_end']) : null,
      latestReading: json['latest_reading'] != null
          ? SensorReading.fromJson(json['latest_reading'])
          : null,
    );
  }

  static double? _toDouble(dynamic val) {
    if (val == null) return null;
    if (val is double) return val;
    if (val is int) return val.toDouble();
    return double.tryParse(val.toString());
  }
}

class BleDevice {
  final String name;
  final String id;
  int rssi;
  bool isConnected;
  bool isClassic; // true = Classic BT (SPP/Serial), false = BLE

  // Live sensor values from BLE
  double? cpm;
  double? pressure;
  double? temperature;
  double? angle;
  double? latitude;
  double? longitude;
  double? altitude;

  BleDevice({
    required this.name,
    required this.id,
    required this.rssi,
    this.isConnected = false,
    this.isClassic = false,
    this.cpm,
    this.pressure,
    this.temperature,
    this.angle,
    this.latitude,
    this.longitude,
    this.altitude,
  });
}
