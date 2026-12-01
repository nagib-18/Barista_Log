import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('coffee_ratings_v1.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(
      path,
      version: 6,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA journal_mode=WAL');
        await db.rawQuery('PRAGMA synchronous=NORMAL');
      },
    );
  }

  // Safely adds a column — silently skips if it already exists.
  Future<void> _addCol(
      Database db, String table, String col, String type) async {
    try {
      final info = await db.rawQuery('PRAGMA table_info($table)');
      final exists = info.any((r) => r['name'] == col);
      if (!exists) await db.execute('ALTER TABLE $table ADD COLUMN $col $type');
    } catch (_) {}
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE home_coffee (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        shot TEXT NOT NULL,
        brand TEXT, blend TEXT, review TEXT,
        rating REAL NOT NULL DEFAULT 3.0,
        date TEXT,
        weight_in REAL, weight_out REAL, ratio REAL,
        roast_id INTEGER,
        shot_time INTEGER,
        grind_setting TEXT,
        brew_temp REAL,
        taste_tag TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE external_coffee (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        blend TEXT, cafe TEXT, city TEXT, country TEXT, notes TEXT,
        rating REAL,
        rating_vibes REAL, rating_coffee REAL, rating_service REAL, rating_price REAL,
        date TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE roasts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        brand TEXT, blend TEXT,
        rating REAL, notes TEXT, date TEXT,
        total_weight REAL, remaining_weight REAL,
        region TEXT, flavor_profile TEXT, price REAL,
        origin TEXT, origin_lat REAL, origin_lng REAL,
        archived INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)
    ''');
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Each step is guarded — safe to run on any older version.
    if (oldVersion < 2) {
      await _addCol(db, 'home_coffee', 'weight_in', 'REAL');
      await _addCol(db, 'home_coffee', 'weight_out', 'REAL');
      await _addCol(db, 'home_coffee', 'ratio', 'REAL');
      await _addCol(db, 'home_coffee', 'roast_id', 'INTEGER');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS roasts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          brand TEXT, blend TEXT, rating REAL, notes TEXT, date TEXT,
          total_weight REAL, remaining_weight REAL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT)
      ''');
    }
    if (oldVersion < 3) {
      await _addCol(db, 'home_coffee', 'shot_time', 'INTEGER');
      await _addCol(db, 'roasts', 'region', 'TEXT');
      await _addCol(db, 'roasts', 'flavor_profile', 'TEXT');
      await _addCol(db, 'external_coffee', 'rating_vibes', 'REAL');
      await _addCol(db, 'external_coffee', 'rating_coffee', 'REAL');
      await _addCol(db, 'external_coffee', 'rating_service', 'REAL');
      await _addCol(db, 'external_coffee', 'rating_price', 'REAL');
    }
    if (oldVersion < 4) {
      await _addCol(db, 'home_coffee', 'grind_setting', 'TEXT');
      await _addCol(db, 'home_coffee', 'brew_temp', 'REAL');
      await _addCol(db, 'home_coffee', 'taste_tag', 'TEXT');
      await _addCol(db, 'roasts', 'price', 'REAL');
    }
    if (oldVersion < 5) {
      await _addCol(db, 'roasts', 'origin', 'TEXT');
      await _addCol(db, 'roasts', 'origin_lat', 'REAL');
      await _addCol(db, 'roasts', 'origin_lng', 'REAL');
    }
    if (oldVersion < 6) {
      // "Finished" bags: hidden from the shelf and shot dropdown, but kept
      // for the coffee passport, stats and AI. Existing bags default to 0.
      await _addCol(db, 'roasts', 'archived', 'INTEGER NOT NULL DEFAULT 0');
    }
  }

  // ── HOME COFFEE ─────────────────────────────────────────────────────
  Future<int> insertHome(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('home_coffee', row);
  }

  Future<List<Map<String, dynamic>>> getHomeLogs() async {
    final db = await instance.database;
    return await db.query('home_coffee', orderBy: 'date DESC');
  }

  /// Most recent [limit] home shots, newest first. Optionally one roast only.
  Future<List<Map<String, dynamic>>> getRecentHomeShots(int limit,
      {int? roastId}) async {
    final db = await instance.database;
    return await db.query(
      'home_coffee',
      where: roastId != null ? 'roast_id = ?' : null,
      whereArgs: roastId != null ? [roastId] : null,
      orderBy: 'date DESC',
      limit: limit,
    );
  }

  Future<Map<String, dynamic>?> getHomeEntry(int id) async {
    final db = await instance.database;
    final r = await db.query('home_coffee', where: 'id = ?', whereArgs: [id]);
    return r.isNotEmpty ? r.first : null;
  }

  // ── EXTERNAL COFFEE ─────────────────────────────────────────────────
  Future<int> insertExternal(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('external_coffee', row);
  }

  Future<List<Map<String, dynamic>>> getExternalLogs() async {
    final db = await instance.database;
    return await db.query('external_coffee', orderBy: 'date DESC');
  }

  Future<List<String>> getDistinctCafes() async {
    final db = await instance.database;
    final r = await db.rawQuery(
      "SELECT DISTINCT cafe FROM external_coffee WHERE cafe IS NOT NULL AND cafe != '' ORDER BY cafe",
    );
    return r.map((row) => row['cafe'] as String).toList();
  }

  // ── ROASTS ──────────────────────────────────────────────────────────
  Future<int> insertRoast(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('roasts', row);
  }

  Future<List<Map<String, dynamic>>> getRoasts() async {
    final db = await instance.database;
    return await db.query('roasts', orderBy: 'date DESC');
  }

  /// Coffees per day (home shots + cafe visits) for the last [days] days,
  /// oldest first. Dates are stored as local ISO strings, so the day is the
  /// first 10 characters. Read-only.
  Future<List<({DateTime day, int home, int out})>> getDailyCoffeeCounts(
      int days) async {
    final db = await instance.database;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: days - 1));
    final from = start.toIso8601String().substring(0, 10);
    Future<Map<String, int>> counts(String table) async {
      final r = await db.rawQuery(
          'SELECT substr(date, 1, 10) AS d, COUNT(*) AS c FROM $table '
          'WHERE substr(date, 1, 10) >= ? GROUP BY d',
          [from]);
      return {for (final x in r) x['d'] as String: (x['c'] as num).toInt()};
    }

    final home = await counts('home_coffee');
    final out = await counts('external_coffee');
    return [
      for (var i = 0; i < days; i++)
        () {
          final d = start.add(Duration(days: i));
          final k = d.toIso8601String().substring(0, 10);
          return (day: d, home: home[k] ?? 0, out: out[k] ?? 0);
        }()
    ];
  }

  /// Best shot for a bean (highest rating, then most recent): matched by
  /// roast id or by brand + blend name. Read-only.
  Future<Map<String, dynamic>?> getBestShot(
      {int? roastId, String? brand, String? blend}) async {
    final db = await instance.database;
    final b = (brand ?? '').trim().toLowerCase();
    final l = (blend ?? '').trim().toLowerCase();
    final byName = b.isNotEmpty || l.isNotEmpty;
    if (roastId == null && !byName) return null;
    final where = [
      if (roastId != null) 'roast_id = ?',
      if (byName)
        "(LOWER(TRIM(IFNULL(brand, ''))) = ? AND LOWER(TRIM(IFNULL(blend, ''))) = ?)",
    ].join(' OR ');
    final r = await db.query(
      'home_coffee',
      where: '($where) AND (weight_in IS NOT NULL OR shot_time IS NOT NULL)',
      whereArgs: [
        if (roastId != null) roastId,
        if (byName) ...[b, l]
      ],
      orderBy: 'rating DESC, date DESC',
      limit: 1,
    );
    return r.isEmpty ? null : r.first;
  }

  /// Most recent grind setting used for a bean (by roast id or brand +
  /// blend). Read-only.
  Future<String?> getLastGrind(
      {int? roastId, String? brand, String? blend}) async {
    final db = await instance.database;
    final b = (brand ?? '').trim().toLowerCase();
    final l = (blend ?? '').trim().toLowerCase();
    final byName = b.isNotEmpty || l.isNotEmpty;
    if (roastId == null && !byName) return null;
    final where = [
      if (roastId != null) 'roast_id = ?',
      if (byName)
        "(LOWER(TRIM(IFNULL(brand, ''))) = ? AND LOWER(TRIM(IFNULL(blend, ''))) = ?)",
    ].join(' OR ');
    final r = await db.query(
      'home_coffee',
      columns: ['grind_setting'],
      where: "($where) AND TRIM(IFNULL(grind_setting, '')) != ''",
      whereArgs: [
        if (roastId != null) roastId,
        if (byName) ...[b, l]
      ],
      orderBy: 'date DESC',
      limit: 1,
    );
    return r.isEmpty ? null : (r.first['grind_setting'] as String).trim();
  }

  /// Most used shot types, most frequent first. Read-only.
  Future<List<String>> getTopShotTypes(int limit) async {
    final db = await instance.database;
    final r = await db.rawQuery(
        "SELECT TRIM(shot) AS s, COUNT(*) AS c FROM home_coffee "
        "WHERE TRIM(IFNULL(shot, '')) != '' GROUP BY LOWER(TRIM(shot)) "
        "ORDER BY c DESC LIMIT ?",
        [limit]);
    return r.map((x) => x['s'] as String).toList();
  }

  /// Distinct brand names from roasts and the espresso log (read-only).
  Future<List<String>> getKnownBrands() async {
    final db = await instance.database;
    final r = await db.rawQuery('''
      SELECT TRIM(brand) AS b FROM roasts
        WHERE TRIM(IFNULL(brand, '')) != ''
      UNION
      SELECT TRIM(brand) FROM home_coffee
        WHERE TRIM(IFNULL(brand, '')) != ''
      ORDER BY 1 LIMIT 150
    ''');
    final seen = <String>{};
    return [
      for (final row in r)
        if (seen.add((row['b'] as String).toLowerCase())) row['b'] as String
    ];
  }

  /// One row per distinct bean (brand + blend, case/space-insensitive) taken
  /// from the espresso log, with aggregated shot data. Read-only; used by the
  /// AI bean finder. Best average shot rating first.
  Future<List<Map<String, dynamic>>> getEspressoBeans() async {
    final db = await instance.database;
    return await db.rawQuery('''
      SELECT TRIM(IFNULL(brand, '')) AS brand,
             TRIM(IFNULL(blend, '')) AS blend,
             COUNT(*) AS shots,
             AVG(rating) AS avg_rating,
             MAX(rating) AS best_rating,
             MIN(rating) AS worst_rating,
             AVG(weight_in) AS avg_dose,
             AVG(weight_out) AS avg_yield,
             AVG(ratio) AS avg_ratio,
             AVG(shot_time) AS avg_time,
             AVG(brew_temp) AS avg_temp,
             GROUP_CONCAT(DISTINCT shot) AS drinks,
             GROUP_CONCAT(DISTINCT roast_id) AS roast_ids,
             MIN(date) AS first_date,
             MAX(date) AS last_date
      FROM home_coffee
      WHERE TRIM(IFNULL(brand, '')) != '' OR TRIM(IFNULL(blend, '')) != ''
      GROUP BY LOWER(TRIM(IFNULL(brand, ''))), LOWER(TRIM(IFNULL(blend, '')))
      ORDER BY avg_rating DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> getActiveRoasts() async {
    final db = await instance.database;
    return await db.query('roasts',
        where: 'remaining_weight > 0 AND IFNULL(archived, 0) = 0',
        orderBy: 'date DESC');
  }

  /// Bags on the shelf (not finished), newest first.
  Future<List<Map<String, dynamic>>> getShelfRoasts() async {
    final db = await instance.database;
    return await db.query('roasts',
        where: 'IFNULL(archived, 0) = 0', orderBy: 'date DESC');
  }

  /// Finished bags: kept for the passport/stats, hidden elsewhere.
  Future<List<Map<String, dynamic>>> getFinishedRoasts() async {
    final db = await instance.database;
    return await db.query('roasts',
        where: 'IFNULL(archived, 0) = 1', orderBy: 'date DESC');
  }

  /// Marks a bag finished (true) or puts it back on the shelf (false).
  /// Nothing is deleted.
  Future<int> setRoastFinished(int roastId, bool finished) async {
    final db = await instance.database;
    return await db.update('roasts', {'archived': finished ? 1 : 0},
        where: 'id = ?', whereArgs: [roastId]);
  }

  Future<List<Map<String, dynamic>>> getRoastsWithCoords() async {
    final db = await instance.database;
    return await db.query('roasts',
        where: 'origin_lat IS NOT NULL AND origin_lng IS NOT NULL',
        orderBy: 'date DESC');
  }

  Future<int> updateRoastRating(int roastId, double newRating) async {
    final db = await instance.database;
    return await db.update('roasts', {'rating': newRating},
        where: 'id = ?', whereArgs: [roastId]);
  }

  Future<int> updateRoastDetails(
      int roastId, Map<String, dynamic> fields) async {
    final db = await instance.database;
    return await db
        .update('roasts', fields, where: 'id = ?', whereArgs: [roastId]);
  }

  Future<int> updateRoastWeight(int roastId, double deduction) async {
    final db = await instance.database;
    return await db.rawUpdate(
      'UPDATE roasts SET remaining_weight = MAX(remaining_weight - ?, 0) WHERE id = ?',
      [deduction, roastId],
    );
  }

  Future<int> restoreRoastWeight(int roastId, double amount) async {
    final db = await instance.database;
    return await db.rawUpdate(
      'UPDATE roasts SET remaining_weight = MIN(remaining_weight + ?, total_weight) WHERE id = ?',
      [amount, roastId],
    );
  }

  Future<Map<String, dynamic>?> getRoast(int id) async {
    final db = await instance.database;
    final r = await db.query('roasts', where: 'id = ?', whereArgs: [id]);
    return r.isNotEmpty ? r.first : null;
  }

  Future<int> deleteRoast(int id) async {
    final db = await instance.database;
    return await db.delete('roasts', where: 'id = ?', whereArgs: [id]);
  }

  // ── DELETE ──────────────────────────────────────────────────────────
  Future<int> deleteItem(int id, String tableName) async {
    final db = await instance.database;
    return await db.delete(tableName, where: 'id = ?', whereArgs: [id]);
  }

  // ── COUNT ───────────────────────────────────────────────────────────
  Future<int> getHomeCount() async {
    final db = await instance.database;
    var x = await db.rawQuery('SELECT COUNT(*) from home_coffee');
    return Sqflite.firstIntValue(x) ?? 0;
  }

  // ── SETTINGS ────────────────────────────────────────────────────────
  Future<String?> getSetting(String key) async {
    final db = await instance.database;
    final r = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return r.isNotEmpty ? r.first['value'] as String? : null;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await instance.database;
    await db.insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> getShotsSinceReset() async {
    final totalCount = await getHomeCount();
    final baseStr = await getSetting('cleaning_counter_base');
    final base = int.tryParse(baseStr ?? '0') ?? 0;
    return totalCount - base;
  }

  Future<void> resetCleaningCounter() async {
    final total = await getHomeCount();
    await setSetting('cleaning_counter_base', total.toString());
  }

  // ── DISTINCT VALUES (for dashboard filters) ────────────────────────
  Future<List<String>> getDistinctHomeValues(String column) async {
    final db = await instance.database;
    if (column == 'shot') {
      // Return the actual stored value (most common variant), deduplicated
      // by the normalised key so "Double espresso" and "double espresso"
      // count as the same group but display as the user typed them.
      final r = await db.rawQuery('''
        SELECT shot FROM home_coffee
        WHERE shot IS NOT NULL AND shot != ''
        GROUP BY LOWER(REPLACE(TRIM(shot), ' ', ''))
        ORDER BY COUNT(*) DESC, shot
      ''');
      return r.map((row) => row['shot'] as String).toList();
    }
    final r = await db.rawQuery(
      "SELECT DISTINCT $column FROM home_coffee WHERE $column IS NOT NULL AND $column != '' ORDER BY $column",
    );
    return r.map((row) => row[column] as String).toList();
  }

  Future<List<String>> getDistinctExternalValues(String column) async {
    final db = await instance.database;
    final r = await db.rawQuery(
      "SELECT DISTINCT $column FROM external_coffee WHERE $column IS NOT NULL AND $column != '' ORDER BY $column",
    );
    return r.map((row) => row[column] as String).toList();
  }

  // ── FILTERED DASHBOARD QUERIES ─────────────────────────────────────
  Future<Map<String, dynamic>> getHomeStats({
    String? brand,
    String? blend,
    String? shot,
  }) async {
    final db = await instance.database;

    // Clauses for simple single-table queries
    final where = <String>[];
    final args = <dynamic>[];
    if (brand != null && brand.isNotEmpty) {
      where.add("brand = ?");
      args.add(brand);
    }
    if (blend != null && blend.isNotEmpty) {
      where.add("blend = ?");
      args.add(blend);
    }
    if (shot != null && shot.isNotEmpty) {
      where.add(
          "LOWER(REPLACE(TRIM(shot), ' ', '')) = LOWER(REPLACE(?, ' ', ''))");
      args.add(shot);
    }
    final wc = where.isNotEmpty ? 'WHERE ${where.join(' AND ')}' : '';
    final and = wc.isEmpty ? 'WHERE' : '$wc AND';

    // Aliased clauses for the JOIN cost query (h. prefix avoids ambiguity)
    final joinWhere = <String>[];
    final joinArgs = <dynamic>[];
    if (brand != null && brand.isNotEmpty) {
      joinWhere.add("h.brand = ?");
      joinArgs.add(brand);
    }
    if (blend != null && blend.isNotEmpty) {
      joinWhere.add("h.blend = ?");
      joinArgs.add(blend);
    }
    if (shot != null && shot.isNotEmpty) {
      joinWhere.add(
          "LOWER(REPLACE(TRIM(h.shot), ' ', '')) = LOWER(REPLACE(?, ' ', ''))");
      joinArgs.add(shot);
    }
    final joinExtra =
        joinWhere.isNotEmpty ? 'AND ${joinWhere.join(' AND ')}' : '';

    final total = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM home_coffee $wc', args)) ??
        0;
    final avgR =
        await db.rawQuery('SELECT AVG(rating) as v FROM home_coffee $wc', args);
    final avgRating = (avgR.first['v'] as num?)?.toDouble() ?? 0.0;

    final bestBlendR = await db.rawQuery(
      "SELECT blend, AVG(rating) as avg_r FROM home_coffee $and blend IS NOT NULL AND blend != '' GROUP BY blend ORDER BY avg_r DESC LIMIT 1",
      args,
    );
    final bestBrandR = await db.rawQuery(
      "SELECT brand, AVG(rating) as avg_r FROM home_coffee $and brand IS NOT NULL AND brand != '' GROUP BY brand ORDER BY avg_r DESC LIMIT 1",
      args,
    );
    final ratioR = await db.rawQuery(
      'SELECT AVG(ratio) as v FROM home_coffee $and ratio IS NOT NULL',
      args,
    );

    // Cost query uses explicit h./r. aliases to avoid column ambiguity
    double? totalCost;
    try {
      final costR = await db.rawQuery('''
        SELECT SUM(h.weight_in * r.price / r.total_weight) as total_cost
        FROM home_coffee h
        JOIN roasts r ON h.roast_id = r.id
        WHERE r.price IS NOT NULL AND r.price > 0
          AND r.total_weight > 0
          AND h.weight_in IS NOT NULL
          $joinExtra
      ''', joinArgs);
      totalCost = (costR.first['total_cost'] as num?)?.toDouble();
    } catch (_) {}

    return {
      'total': total,
      'avgRating': avgRating,
      'bestBlend': bestBlendR.isNotEmpty ? bestBlendR.first['blend'] : null,
      'bestBlendRating': bestBlendR.isNotEmpty
          ? (bestBlendR.first['avg_r'] as num?)?.toDouble()
          : null,
      'bestBrand': bestBrandR.isNotEmpty ? bestBrandR.first['brand'] : null,
      'bestBrandRating': bestBrandR.isNotEmpty
          ? (bestBrandR.first['avg_r'] as num?)?.toDouble()
          : null,
      'avgRatio': (ratioR.first['v'] as num?)?.toDouble() ?? 0.0,
      'totalCost': totalCost,
      'avgCostPerShot':
          (totalCost != null && total > 0) ? totalCost / total : null,
    };
  }

  Future<Map<String, dynamic>> getExternalStats({
    String? city,
    String? country,
  }) async {
    final db = await instance.database;
    final where = <String>[];
    final args = <dynamic>[];
    if (city != null && city.isNotEmpty) {
      where.add("city = ?");
      args.add(city);
    }
    if (country != null && country.isNotEmpty) {
      where.add("country = ?");
      args.add(country);
    }
    final wc = where.isNotEmpty ? 'WHERE ${where.join(' AND ')}' : '';
    final and = wc.isEmpty ? 'WHERE' : '$wc AND';

    final total = Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM external_coffee $wc', args)) ??
        0;
    final avgR = await db.rawQuery(
        'SELECT AVG(rating) as v FROM external_coffee $wc', args);
    final avgRating = (avgR.first['v'] as num?)?.toDouble() ?? 0.0;

    final bestCafeR = await db.rawQuery(
      "SELECT cafe, AVG(rating) as avg_r FROM external_coffee $and cafe IS NOT NULL AND cafe != '' GROUP BY cafe ORDER BY avg_r DESC LIMIT 1",
      args,
    );
    final bestCityR = await db.rawQuery(
      "SELECT city, AVG(rating) as avg_r FROM external_coffee $and city IS NOT NULL AND city != '' GROUP BY city ORDER BY avg_r DESC LIMIT 1",
      args,
    );
    final cityRatings = await db.rawQuery(
      "SELECT city, AVG(rating) as avg_r, COUNT(*) as cnt FROM external_coffee $and city IS NOT NULL AND city != '' GROUP BY city ORDER BY avg_r DESC",
      args,
    );

    return {
      'total': total,
      'avgRating': avgRating,
      'bestCafe': bestCafeR.isNotEmpty ? bestCafeR.first['cafe'] : null,
      'bestCafeRating': bestCafeR.isNotEmpty
          ? (bestCafeR.first['avg_r'] as num?)?.toDouble()
          : null,
      'bestCity': bestCityR.isNotEmpty ? bestCityR.first['city'] : null,
      'bestCityRating': bestCityR.isNotEmpty
          ? (bestCityR.first['avg_r'] as num?)?.toDouble()
          : null,
      'cityRatings': cityRatings,
    };
  }
}
