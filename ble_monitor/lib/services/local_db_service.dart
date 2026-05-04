import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/models.dart';

class LocalDbService {
  static final _instance = LocalDbService._internal();
  factory LocalDbService() => _instance;
  LocalDbService._internal();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'ble_monitor.db');

    return await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE readings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            device_name TEXT,
            device_mac TEXT,
            cpm REAL,
            pressure REAL,
            temperature REAL,
            angle REAL,
            latitude REAL,
            longitude REAL,
            altitude REAL,
            rssi INTEGER,
            recorded_at TEXT
          )
        ''');
      },
    );
  }

  Future<void> insertReading(SensorReading reading) async {
    final db = await database;
    
    // Keep data up to 2 hours
    final twoHoursAgo = DateTime.now().subtract(const Duration(hours: 2)).toIso8601String();
    await db.delete('readings', where: 'recorded_at < ?', whereArgs: [twoHoursAgo]);

    final map = reading.toJson();
    if (map['recorded_at'] == null) {
      map['recorded_at'] = DateTime.now().toIso8601String();
    }
    await db.insert('readings', map);
  }

  Future<DashboardPeaks> getPeaks({double hours = 2.0}) async {
    final db = await database;
    final timeLimit = DateTime.now().subtract(Duration(minutes: (hours * 60).toInt())).toIso8601String();
    
    final result = await db.rawQuery('''
      SELECT 
        MAX(cpm) as peak_cpm, 
        MAX(pressure) as peak_pressure, 
        MAX(temperature) as peak_temperature, 
        MAX(angle) as peak_angle, 
        MAX(latitude) as peak_latitude, 
        MAX(longitude) as peak_longitude, 
        MAX(altitude) as peak_altitude,
        COUNT(*) as total_readings
      FROM readings
      WHERE recorded_at >= ?
    ''', [timeLimit]);

    final data = result.first;
    
    // Get latest reading
    final latestResult = await db.query(
      'readings', 
      where: 'recorded_at >= ?', 
      whereArgs: [timeLimit],
      orderBy: 'recorded_at DESC', 
      limit: 1
    );
    
    SensorReading? latestReading;
    if (latestResult.isNotEmpty) {
      latestReading = SensorReading.fromJson(latestResult.first);
    }

    final windowStart = DateTime.now().subtract(Duration(minutes: (hours * 60).toInt()));
    final windowEnd = DateTime.now();

    return DashboardPeaks.fromJson({
      'peak_cpm': data['peak_cpm'],
      'peak_pressure': data['peak_pressure'],
      'peak_temperature': data['peak_temperature'],
      'peak_angle': data['peak_angle'],
      'peak_latitude': data['peak_latitude'],
      'peak_longitude': data['peak_longitude'],
      'peak_altitude': data['peak_altitude'],
      'total_readings': data['total_readings'],
      'window_start': windowStart.toIso8601String(),
      'window_end': windowEnd.toIso8601String(),
      'latest_reading': latestReading?.toJson(),
    });
  }

  Future<List<SensorReading>> getHistory({int hours = 24}) async {
    final db = await database;
    final timeLimit = DateTime.now().subtract(Duration(hours: hours)).toIso8601String();
    
    final result = await db.query(
      'readings',
      where: 'recorded_at >= ?',
      whereArgs: [timeLimit],
      orderBy: 'recorded_at DESC',
    );
    
    return result.map((e) => SensorReading.fromJson(e)).toList();
  }
}
