// UI smoke test: renders every main screen with sample data in a throwaway
// database and fails on layout overflows or exceptions.
//
// Optional screenshots: set SCREENSHOT_DIR (and FLUTTER_FONT_DIR pointing at
// Flutter's bin/cache/artifacts/material_fonts for real text):
//   SCREENSHOT_DIR=/tmp/shots FLUTTER_FONT_DIR=... flutter test test/ui_smoke_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:barista_log/db_helper.dart';
import 'package:barista_log/main.dart';
import 'package:barista_log/pages/map_page.dart';
import 'package:barista_log/pages/wrapped_page.dart';
import 'package:barista_log/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _shotDir = Platform.environment['SCREENSHOT_DIR'];
final _fontDir = Platform.environment['FLUTTER_FONT_DIR'];
final _frame = GlobalKey();

Future<void> _loadFonts() async {
  if (_fontDir == null) return;
  Future<ByteData> f(String name) async =>
      ByteData.sublistView(await File('$_fontDir/$name').readAsBytes());
  await (FontLoader('Roboto')
        ..addFont(f('Roboto-Regular.ttf'))
        ..addFont(f('Roboto-Medium.ttf'))
        ..addFont(f('Roboto-Bold.ttf'))
        ..addFont(f('Roboto-Black.ttf')))
      .load();
  await (FontLoader('MaterialIcons')..addFont(f('MaterialIcons-Regular.otf')))
      .load();
  // Glyph fallback for symbols Roboto lacks (★, →), like Android does.
  const dejavu = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
  if (File(dejavu).existsSync()) {
    await (FontLoader('DejaVu Sans')
          ..addFont(Future.value(
              ByteData.sublistView(File(dejavu).readAsBytesSync()))))
        .load();
  }
}

Future<void> _seed() async {
  final db = await DatabaseHelper.instance.database;
  for (final t in ['home_coffee', 'external_coffee', 'roasts', 'settings']) {
    await db.delete(t);
  }
  final now = DateTime.now();
  String ago(int days, [int hour = 8]) =>
      DateTime(now.year, now.month, now.day, hour, 15)
          .subtract(Duration(days: days))
          .toIso8601String();

  final roasts = [
    [
      'Friedhats',
      'Ethiopia Guji',
      4.6,
      'Guji, Ethiopia',
      5.9,
      38.9,
      'peach,jasmine,bergamot',
      16.5
    ],
    [
      'Friedhats',
      'Ethiopia Guji',
      4.4,
      'Guji, Ethiopia',
      5.9,
      38.9,
      'peach,jasmine',
      17.0
    ],
    [
      'Onyx',
      'Colombia Huila',
      4.1,
      'Huila, Colombia',
      2.5,
      -75.5,
      'caramel,red apple',
      15.0
    ],
    [
      'Kawa',
      'Kenya Nyeri AA',
      3.8,
      'Nyeri, Kenya',
      -0.42,
      36.95,
      'blackcurrant,tomato',
      18.0
    ],
    [
      'Lavazza',
      'Crema e Gusto',
      2.2,
      'Minas Gerais, Brazil',
      -18.9,
      -47.0,
      'chocolate',
      12.0
    ],
  ];
  final ids = <int>[];
  for (var i = 0; i < roasts.length; i++) {
    final r = roasts[i];
    ids.add(await db.insert('roasts', {
      'brand': r[0],
      'blend': r[1],
      'rating': r[2],
      'origin': r[3],
      'origin_lat': r[4],
      'origin_lng': r[5],
      'flavor_profile': r[6],
      'price': r[7],
      'total_weight': 250.0,
      'remaining_weight': 250.0 - 40 * i,
      'region': i == 0 ? 'Hambela' : null,
      'date': ago(40 - i * 7),
      'notes': i == 3 ? 'Washed · light roast' : null,
      'archived': i == 3 ? 1 : 0, // the Kenya bag is finished
    }));
  }
  final tags = ['Balanced', 'Slightly Sour', 'Balanced', 'Bitter', 'Sour'];
  for (var d = 0; d < 20; d++) {
    final ri = d % roasts.length;
    await db.insert('home_coffee', {
      'shot': d % 4 == 0 ? 'Flat White' : 'Espresso',
      'brand': roasts[ri][0],
      'blend': roasts[ri][1],
      'roast_id': ids[ri],
      'rating': (roasts[ri][2] as double) - (d % 3) * 0.3,
      'date': ago(d ~/ 2, 7 + d % 3),
      'weight_in': 18.0,
      'weight_out': 36.0 + d % 4,
      'ratio': (36.0 + d % 4) / 18,
      'shot_time': 26 + d % 6,
      'grind_setting': '${10 + d % 3}',
      'brew_temp': 93.0,
      'taste_tag': tags[d % 5],
      'review': d % 2 == 0 ? 'juicy, bright finish' : 'a bit thin',
    });
  }
  for (var d = 0; d < 6; d++) {
    await db.insert('external_coffee', {
      'cafe': d.isEven ? 'Lot Sixty One' : 'White Label',
      'city': 'Amsterdam',
      'country': 'Netherlands',
      'blend': 'House',
      'rating': 4.0,
      'rating_vibes': 4.0,
      'rating_coffee': 4.5,
      'rating_service': 3.5,
      'rating_price': 3.0,
      'date': ago(d * 2, 14),
    });
  }
}

/// App theme plus the DejaVu glyph fallback (Android has its own).
ThemeData _theme() {
  final t = AppTheme.light();
  return t.copyWith(
      textTheme: t.textTheme.apply(fontFamilyFallback: ['DejaVu Sans']));
}

Widget _app(Widget home) => RepaintBoundary(
      key: _frame,
      child: MaterialApp(
          debugShowCheckedModeBanner: false, theme: _theme(), home: home),
    );

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shotDir == null) return;
  await tester.runAsync(() async {
    final boundary =
        _frame.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shotDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await _loadFonts();
  });

  setUp(() async {
    await _seed();
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('main tabs render without overflow', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(const MainApp()));
    await _settle(tester);
    expect(find.text('coffees today'), findsOneWidget);
    await _shot(tester, '1_today');

    final labels = {
      'Home': '2_espresso_in',
      'Cafés': '3_cafes',
      'Beans': '4_roasts',
      'Settings': '5_settings'
    };
    for (final e in labels.entries) {
      await tester.tap(find.text(e.key).last);
      await _settle(tester);
      await _shot(tester, e.value);
    }

    // Beans tab: finished bags are tucked away, not deleted.
    await tester.tap(find.text('Beans').last);
    await _settle(tester);
    await tester.scrollUntilVisible(find.text('Finished bags (1)'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Finished bags (1)'), findsOneWidget);
    expect(find.text('Kenya Nyeri AA'), findsNothing); // hidden until opened
    await tester.tap(find.text('Finished bags (1)'));
    await _settle(tester);
    expect(find.text('Kenya Nyeri AA'), findsOneWidget);
    await _shot(tester, '4b_finished_bags');

    // Recipe memory appears after picking a bag.
    await tester.tap(find.text('Home').last);
    await _settle(tester);
    await tester.tap(find.byType(DropdownButtonFormField<int?>));
    await _settle(tester);
    // Finished bags are not offered for new shots.
    expect(find.textContaining('Kenya Nyeri'), findsNothing);
    await tester.tap(find.textContaining('Ethiopia Guji').last);
    await _settle(tester);
    expect(find.textContaining('Your best'), findsOneWidget);
    await _shot(tester, '2b_recipe_memory');

    // "Use this" fills only the inputs (dose, grind, temp), never the
    // results that change every shot (yield, time).
    await tester.tap(find.text('Use this'));
    await _settle(tester);
    String field(String label) => tester
        .widget<TextField>(find.widgetWithText(TextField, label))
        .controller!
        .text;
    expect(field('Dose'), isNotEmpty);
    expect(field('Grind'), isNotEmpty);
    expect(field('Yield'), isEmpty);
    expect(field('Time'), isEmpty);
  });

  testWidgets('coffee passport map renders', (tester) async {
    await phone(tester);
    // Tiles can't load in tests (no network); ignore only those errors.
    final original = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.toString();
      if (s.contains('HTTP') ||
          s.contains('NetworkImage') ||
          s.contains('tile') ||
          s.contains('400')) {
        return;
      }
      original?.call(d);
    };
    addTearDown(() => FlutterError.onError = original);
    await tester.pumpWidget(_app(const MapPage()));
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await _settle(tester);
    expect(find.text('countries'), findsOneWidget);
    // The finished Kenya bag still counts in the passport: 4 countries.
    expect(find.text('4'), findsNWidgets(2));
    await _shot(tester, '6_map');
    await tester.tap(find.text('2').first); // the Guji pin (2 bags)
    await _settle(tester);
    await _shot(tester, '6b_map_origin');
  });

  testWidgets('wrapped story renders', (tester) async {
    await phone(tester);
    await tester.pumpWidget(_app(WrappedPage(year: DateTime.now().year)));
    await _settle(tester);
    await _shot(tester, '7_wrapped_0');
    for (var i = 1; i <= 3; i++) {
      await tester.tapAt(const Offset(350, 400));
      await _settle(tester);
      await _shot(tester, '7_wrapped_$i');
    }
  });
}
