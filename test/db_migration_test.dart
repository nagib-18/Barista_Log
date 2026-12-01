// Upgrading an existing (v5) database must keep every row, and existing bags
// must stay on the shelf (not finished) after the v6 "archived" column.
//
// Run on its own (it uses the app's real database file name):
//   flutter test test/db_migration_test.dart
import 'dart:io';

import 'package:barista_log/db_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('v5 → v6 upgrade keeps all data and leaves bags on the shelf', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final path = join(await getDatabasesPath(), 'coffee_ratings_v1.db');
    for (final suffix in ['', '-wal', '-shm']) {
      final f = File('$path$suffix');
      if (f.existsSync()) f.deleteSync();
    }

    // Exactly the schema the app shipped with at version 5.
    final old = await openDatabase(path, version: 5, onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE home_coffee (
          id INTEGER PRIMARY KEY AUTOINCREMENT, shot TEXT NOT NULL,
          brand TEXT, blend TEXT, review TEXT,
          rating REAL NOT NULL DEFAULT 3.0, date TEXT,
          weight_in REAL, weight_out REAL, ratio REAL, roast_id INTEGER,
          shot_time INTEGER, grind_setting TEXT, brew_temp REAL, taste_tag TEXT)''');
      await db.execute('''
        CREATE TABLE external_coffee (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          blend TEXT, cafe TEXT, city TEXT, country TEXT, notes TEXT, rating REAL,
          rating_vibes REAL, rating_coffee REAL, rating_service REAL,
          rating_price REAL, date TEXT)''');
      await db.execute('''
        CREATE TABLE roasts (
          id INTEGER PRIMARY KEY AUTOINCREMENT, brand TEXT, blend TEXT,
          rating REAL, notes TEXT, date TEXT,
          total_weight REAL, remaining_weight REAL,
          region TEXT, flavor_profile TEXT, price REAL,
          origin TEXT, origin_lat REAL, origin_lng REAL)''');
      await db
          .execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)');
    });
    final roastId = await old.insert('roasts', {
      'brand': 'Friedhats',
      'blend': 'Guji',
      'rating': 4.5,
      'total_weight': 250.0,
      'remaining_weight': 10.0,
      'origin': 'Guji, Ethiopia',
      'origin_lat': 5.9,
      'origin_lng': 38.9,
      'date': '2026-11-01T08:00:00.000',
    });
    await old.insert('home_coffee', {
      'shot': 'Espresso',
      'brand': 'Friedhats',
      'blend': 'Guji',
      'roast_id': roastId,
      'rating': 4.5,
      'weight_in': 18.0,
      'grind_setting': '12',
      'date': '2026-11-02T08:00:00.000',
    });
    await old.insert('external_coffee', {
      'cafe': 'Lot Sixty One',
      'rating': 4.0,
      'date': '2026-11-03T14:00:00.000',
    });
    await old.insert('settings', {'key': 'mistral_api_key', 'value': 'k'});
    await old.close();

    // Open with the app's helper → runs the upgrade to v6.
    final db = await DatabaseHelper.instance.database;
    expect(await db.getVersion(), 6);
    expect((await db.query('home_coffee')).length, 1);
    expect((await db.query('external_coffee')).length, 1);
    expect((await db.query('settings')).length, 1);
    final roasts = await db.query('roasts');
    expect(roasts.length, 1);
    expect(roasts.first['archived'], 0);
    expect(roasts.first['brand'], 'Friedhats');

    final h = DatabaseHelper.instance;
    expect((await h.getShelfRoasts()).length, 1);
    expect((await h.getActiveRoasts()).length, 1);

    // Finishing hides it from the shelf and dropdown, keeps it everywhere else.
    await h.setRoastFinished(roastId, true);
    expect(await h.getShelfRoasts(), isEmpty);
    expect(await h.getActiveRoasts(), isEmpty);
    expect((await h.getFinishedRoasts()).length, 1);
    expect((await h.getRoastsWithCoords()).length, 1); // still on the map
    expect((await db.query('roasts')).length, 1); // nothing deleted
    expect(await h.getLastGrind(roastId: roastId), '12');

    await h.setRoastFinished(roastId, false);
    expect((await h.getShelfRoasts()).length, 1);
  });
}
