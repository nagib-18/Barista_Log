import 'dart:convert';
import 'dart:io';
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'db_helper.dart';

/// Full backup (export) and import of the app's data as CSV.
///
/// Export writes one CSV per table using the raw database column names.
/// Import accepts those backup files AND the older per-page "Export CSV"
/// files (pretty headers like "Weight In", "Brew Temp (°C)").
class CsvBackup {
  // ── Table schemas (column -> type) ──────────────────────────────────
  static const _homeCols = {
    'shot': 'text',
    'brand': 'text',
    'blend': 'text',
    'review': 'text',
    'rating': 'num',
    'date': 'text',
    'weight_in': 'num',
    'weight_out': 'num',
    'ratio': 'num',
    'roast_id': 'int',
    'shot_time': 'int',
    'grind_setting': 'text',
    'brew_temp': 'num',
    'taste_tag': 'text',
  };
  static const _externalCols = {
    'blend': 'text',
    'cafe': 'text',
    'city': 'text',
    'country': 'text',
    'notes': 'text',
    'rating': 'num',
    'rating_vibes': 'num',
    'rating_coffee': 'num',
    'rating_service': 'num',
    'rating_price': 'num',
    'date': 'text',
  };
  static const _roastCols = {
    'brand': 'text',
    'blend': 'text',
    'rating': 'num',
    'notes': 'text',
    'date': 'text',
    'total_weight': 'num',
    'remaining_weight': 'num',
    'region': 'text',
    'flavor_profile': 'text',
    'price': 'num',
    'origin': 'text',
    'origin_lat': 'num',
    'origin_lng': 'num',
    'archived': 'int',
  };

  // Header aliases from the old pretty exports (normalised -> column).
  static const _homeAliases = {
    'weightin': 'weight_in',
    'dosein': 'weight_in',
    'weightout': 'weight_out',
    'yieldout': 'weight_out',
    'shottimes': 'shot_time',
    'shottime': 'shot_time',
    'grindsetting': 'grind_setting',
    'brewtempc': 'brew_temp',
    'brewtemp': 'brew_temp',
    'tastetag': 'taste_tag',
    'roastid': 'roast_id',
  };
  static const _externalAliases = {
    'vibes': 'rating_vibes',
    'ratingvibes': 'rating_vibes',
    'coffee': 'rating_coffee',
    'ratingcoffee': 'rating_coffee',
    'service': 'rating_service',
    'ratingservice': 'rating_service',
    'price': 'rating_price',
    'ratingprice': 'rating_price',
    'overall': 'rating',
  };
  static const _roastAliases = {
    'totalweight': 'total_weight',
    'remainingweight': 'remaining_weight',
    'flavorprofile': 'flavor_profile',
    'originlat': 'origin_lat',
    'originlng': 'origin_lng',
  };

  static String _norm(String h) =>
      h.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  // ── EXPORT ──────────────────────────────────────────────────────────
  /// Writes all three tables to CSV files and opens the share sheet
  /// (save to Google Drive / Files / email them to yourself).
  static Future<void> exportAll() async {
    final db = await DatabaseHelper.instance.database;
    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
    final files = <XFile>[];

    for (final table in ['roasts', 'home_coffee', 'external_coffee']) {
      final rows = await db.query(table, orderBy: 'id');
      final info = await db.rawQuery('PRAGMA table_info($table)');
      final cols = info.map((r) => r['name'] as String).toList();
      final data = <List<dynamic>>[
        cols,
        for (final r in rows) [for (final c in cols) r[c]],
      ];
      final path = '${dir.path}/barista_backup_${table}_$stamp.csv';
      await File(path).writeAsString(const ListToCsvConverter().convert(data));
      files.add(XFile(path));
    }
    await Share.shareXFiles(files, text: 'Barista Log backup $stamp');
  }

  // ── IMPORT ──────────────────────────────────────────────────────────
  /// Lets the user pick one or more CSV files and imports them.
  /// Returns a human-readable summary, or null if the user cancelled.
  static Future<String?> pickAndImport() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any, // csv MIME filtering is unreliable on Android
      allowMultiple: true,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return null;

    // Parse everything first, then import roasts before shots so that
    // roast_id links survive a full restore.
    final parsed = <({String name, String table, List<List<dynamic>> rows})>[];
    final problems = <String>[];
    for (final f in picked.files) {
      try {
        final bytes = f.bytes ?? await File(f.path!).readAsBytes();
        var text = utf8.decode(bytes, allowMalformed: true);
        if (text.startsWith('﻿')) text = text.substring(1); // Excel BOM
        text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
        final rows =
            const CsvToListConverter(eol: '\n', shouldParseNumbers: false)
                .convert(text)
                .where((r) => r.any((c) => c.toString().trim().isNotEmpty))
                .toList();
        if (rows.length < 2) {
          problems.add('${f.name}: no data rows');
          continue;
        }
        final table = _detectTable(rows.first);
        if (table == null) {
          problems.add('${f.name}: not a Barista Log CSV');
          continue;
        }
        parsed.add((name: f.name, table: table, rows: rows));
      } catch (e) {
        problems.add('${f.name}: $e');
      }
    }
    const order = {'roasts': 0, 'home_coffee': 1, 'external_coffee': 2};
    parsed.sort((a, b) => order[a.table]!.compareTo(order[b.table]!));

    final lines = <String>[];
    for (final p in parsed) {
      final r = await _importRows(p.table, p.rows);
      final label = {
        'roasts': 'roasts',
        'home_coffee': 'home shots',
        'external_coffee': 'cafe visits',
      }[p.table];
      lines.add('${p.name}: ${r.added} $label added'
          '${r.skipped > 0 ? ', ${r.skipped} duplicates skipped' : ''}');
    }
    return [...lines, ...problems].join('\n');
  }

  static String? _detectTable(List<dynamic> header) {
    final h = header.map((e) => _norm(e.toString())).toSet();
    if (h.contains('cafe')) return 'external_coffee';
    if (h.contains('shot')) return 'home_coffee';
    if (h.contains('totalweight') || h.contains('remainingweight')) {
      return 'roasts';
    }
    return null;
  }

  static dynamic _convert(String raw, String type) {
    final v = raw.trim();
    if (v.isEmpty || v.toLowerCase() == 'null') return null;
    switch (type) {
      case 'num':
        return double.tryParse(v.replaceAll(',', '.'));
      case 'int':
        return double.tryParse(v.replaceAll(',', '.'))?.round();
      default:
        return v;
    }
  }

  static Future<({int added, int skipped})> _importRows(
      String table, List<List<dynamic>> rows) async {
    final db = await DatabaseHelper.instance.database;
    final schema = switch (table) {
      'home_coffee' => _homeCols,
      'external_coffee' => _externalCols,
      _ => _roastCols,
    };
    final aliases = switch (table) {
      'home_coffee' => _homeAliases,
      'external_coffee' => _externalAliases,
      _ => _roastAliases,
    };

    // Map each CSV column index to a DB column (or null to ignore).
    final normCols = {for (final c in schema.keys) _norm(c): c};
    final header = rows.first.map((e) => e.toString()).toList();
    int? idIndex;
    final colAt = <int, String>{};
    for (var i = 0; i < header.length; i++) {
      final n = _norm(header[i]);
      if (n == 'id') {
        idIndex = i;
        continue;
      }
      final col = aliases[n] ?? normCols[n];
      if (col != null && !colAt.containsValue(col)) colAt[i] = col;
    }

    var added = 0, skipped = 0;
    await db.transaction((txn) async {
      for (final row in rows.skip(1)) {
        final values = <String, dynamic>{};
        colAt.forEach((i, col) {
          if (i < row.length) {
            final v = _convert(row[i].toString(), schema[col]!);
            if (v != null) values[col] = v;
          }
        });
        if (values.isEmpty) continue;

        // Required fields / defaults.
        if (table == 'home_coffee') {
          values['shot'] ??= 'Espresso';
          values['rating'] ??= 3.0;
        }

        // Duplicate check: same date (+ shot/cafe/brand) already in DB.
        final date = values['date'];
        if (date != null) {
          final key = switch (table) {
            'home_coffee' => 'shot',
            'external_coffee' => 'cafe',
            _ => 'brand',
          };
          final dup = await txn.query(table,
              where: 'date = ? AND IFNULL($key, \'\') = ?',
              whereArgs: [date, values[key] ?? ''],
              limit: 1);
          if (dup.isNotEmpty) {
            skipped++;
            continue;
          }
        }

        // Keep the original roast id when it's free, so shots stay linked.
        if (table == 'roasts' && idIndex != null && idIndex < row.length) {
          final oldId = _convert(row[idIndex].toString(), 'int') as int?;
          if (oldId != null) {
            final taken = await txn.query('roasts',
                where: 'id = ?', whereArgs: [oldId], limit: 1);
            if (taken.isEmpty) values['id'] = oldId;
          }
        }
        // Drop roast links that point to a roast that doesn't exist.
        if (table == 'home_coffee' && values['roast_id'] != null) {
          final exists = await txn.query('roasts',
              where: 'id = ?', whereArgs: [values['roast_id']], limit: 1);
          if (exists.isEmpty) values.remove('roast_id');
        }

        await txn.insert(table, values);
        added++;
      }
    });
    return (added: added, skipped: skipped);
  }
}
