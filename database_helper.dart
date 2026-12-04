import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._();

  DatabaseHelper._();

  Database? _database;

  Future<Database> get database async {
    return _database ??= await initDatabase();
  }

  Future<Database> initDatabase() async {
    final path = join(await getDatabasesPath(), 'skycast_weather.db');

    return await openDatabase(path, version: 1, onCreate: createTables);
  }

  // Create Database Tables

  Future<void> createTables(Database db, int version) async {
    await db.execute('''
      CREATE TABLE favorite_cities (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        UNIQUE(latitude, longitude)
      )
    ''');

    await db.execute('''
      CREATE TABLE search_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        city TEXT NOT NULL,
        searched_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE weather_cache (
        city TEXT PRIMARY KEY,
        weather_data TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE app_settings (
        setting_key TEXT PRIMARY KEY,
        setting_value TEXT NOT NULL
      )
    ''');
  }

  // Insert Favourite City

  Future<int> insertCity(String name, double latitude, double longitude) async {
    final db = await database;

    return await db.insert('favorite_cities', {
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  // Read Favourite Cities

  Future<List<Map<String, dynamic>>> getCities() async {
    final db = await database;
    return await db.query('favorite_cities');
  }

  // Update City

  Future<int> updateCity(int id, String name) async {
    final db = await database;

    return await db.update(
      'favorite_cities',
      {'name': name},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // Delete City

  Future<int> deleteCity(int id) async {
    final db = await database;

    return await db.delete('favorite_cities', where: 'id = ?', whereArgs: [id]);
  }

  // Save Search History

  Future<void> saveSearch(String city) async {
    final db = await database;

    await db.insert('search_history', {
      'city': city,
      'searched_at': DateTime.now().toIso8601String(),
    });
  }

  // Read Search History

  Future<List<Map<String, dynamic>>> getHistory() async {
    final db = await database;

    return await db.query('search_history', orderBy: 'id DESC');
  }

  // Clear Search History

  Future<void> clearHistory() async {
    final db = await database;
    await db.delete('search_history');
  }

  // Save Weather Data

  Future<void> saveWeather(String city, String weatherData) async {
    final db = await database;

    await db.insert('weather_cache', {
      'city': city,
      'weather_data': weatherData,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // Read Offline Weather

  Future<Map<String, dynamic>?> getWeather(String city) async {
    final db = await database;

    final result = await db.query(
      'weather_cache',
      where: 'city = ?',
      whereArgs: [city],
    );

    return result.isEmpty ? null : result.first;
  }

  // Save Settings

  Future<void> saveSetting(String key, String value) async {
    final db = await database;

    await db.insert('app_settings', {
      'setting_key': key,
      'setting_value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // Read Settings

  Future<String?> getSetting(String key) async {
    final db = await database;

    final result = await db.query(
      'app_settings',
      where: 'setting_key = ?',
      whereArgs: [key],
    );

    return result.isEmpty ? null : result.first['setting_value'] as String;
  }
}
