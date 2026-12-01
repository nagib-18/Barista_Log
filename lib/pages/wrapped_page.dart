import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../db_helper.dart';

/// One story card of the year-in-review.
class _Slide {
  final List<Color> colors;
  final IconData icon;
  final String kicker; // small line above
  final String big; // the headline number / name
  final String title;
  final List<String> lines;
  const _Slide({
    required this.colors,
    required this.icon,
    required this.kicker,
    required this.big,
    required this.title,
    this.lines = const [],
  });
}

/// "Barista Log Wrapped": a swipeable story of the user's coffee year.
class WrappedPage extends StatefulWidget {
  final int year;
  const WrappedPage({super.key, required this.year});
  @override
  State<WrappedPage> createState() => _WrappedPageState();
}

class _WrappedPageState extends State<WrappedPage> {
  final _pager = PageController();
  final _shotKey = GlobalKey();
  List<_Slide> _slides = [];
  int _page = 0;
  bool _loading = true;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  static String _bean(Map<String, dynamic> s) {
    final b = [s['brand'], s['blend']]
        .where((e) => e != null && e.toString().trim().isNotEmpty)
        .map((e) => e.toString().trim())
        .join(' – ');
    return b;
  }

  Future<void> _build() async {
    final db = DatabaseHelper.instance;
    final y = '${widget.year}';
    bool inYear(Map<String, dynamic> r) =>
        (r['date'] as String? ?? '').startsWith(y);
    final shots = (await db.getHomeLogs()).where(inYear).toList();
    final visits = (await db.getExternalLogs()).where(inYear).toList();
    final roasts = (await db.getRoasts()).where(inYear).toList();

    final slides = <_Slide>[];
    final total = shots.length + visits.length;
    final fmt1 = NumberFormat('#,##0.0');

    slides.add(_Slide(
      colors: const [Color(0xFF3E2723), Color(0xFF8D6E63)],
      icon: Icons.coffee,
      kicker: 'BARISTA LOG WRAPPED',
      big: y,
      title: total == 0
          ? 'No coffees logged in $y yet.'
          : 'Your year in coffee. Tap to begin →',
    ));
    if (total == 0) {
      _finish(slides);
      return;
    }

    // Total
    // Average from the first coffee logged this year, not 1 January.
    final dates = [...shots, ...visits]
        .map((r) => DateTime.tryParse(r['date'] ?? ''))
        .whereType<DateTime>();
    final start = dates.isEmpty
        ? DateTime(widget.year)
        : dates.reduce((a, b) => a.isBefore(b) ? a : b);
    final now = DateTime.now();
    final end = now.year == widget.year ? now : DateTime(widget.year, 12, 31);
    final weeks = ((end.difference(start).inDays + 1) / 7).clamp(1.0, 53.0);
    slides.add(_Slide(
      colors: const [Color(0xFFBF360C), Color(0xFFFF8A65)],
      icon: Icons.local_cafe,
      kicker: 'THIS YEAR YOU HAD',
      big: '$total',
      title: total == 1 ? 'coffee' : 'coffees',
      lines: [
        '${shots.length} pulled at home · ${visits.length} at cafés',
        "That's ${fmt1.format(total / weeks)} a week",
      ],
    ));

    // Grams & recipe
    final doses = shots
        .map((s) => (s['weight_in'] as num?)?.toDouble())
        .whereType<double>();
    final times = shots
        .map((s) => (s['shot_time'] as num?)?.toDouble())
        .whereType<double>();
    if (doses.isNotEmpty) {
      final grams = doses.reduce((a, b) => a + b);
      slides.add(_Slide(
        colors: const [Color(0xFF1B5E20), Color(0xFF66BB6A)],
        icon: Icons.scale,
        kicker: 'YOU GROUND',
        big: grams >= 1000
            ? '${fmt1.format(grams / 1000)} kg'
            : '${grams.round()} g',
        title: 'of coffee',
        lines: [
          'Average dose ${fmt1.format(grams / doses.length)} g',
          if (times.isNotEmpty)
            'Average shot ${(times.reduce((a, b) => a + b) / times.length).round()} s',
        ],
      ));
    }

    // Top beans
    final byBean = <String, List<Map<String, dynamic>>>{};
    for (final s in shots) {
      final b = _bean(s);
      if (b.isNotEmpty) byBean.putIfAbsent(b.toLowerCase(), () => []).add(s);
    }
    if (byBean.isNotEmpty) {
      final most = byBean.values.reduce((a, b) => a.length >= b.length ? a : b);
      double avg(List<Map<String, dynamic>> l) =>
          l
              .map((s) => (s['rating'] as num?)?.toDouble() ?? 0)
              .reduce((a, b) => a + b) /
          l.length;
      final rated = byBean.values.where((l) => l.length >= 3).toList();
      final best = rated.isEmpty
          ? null
          : rated.reduce((a, b) => avg(a) >= avg(b) ? a : b);
      slides.add(_Slide(
        colors: const [Color(0xFF4A148C), Color(0xFFBA68C8)],
        icon: Icons.emoji_events,
        kicker: 'YOUR MOST BREWED BEAN',
        big: _bean(most.first),
        title: '${most.length} shots',
        lines: [
          if (best != null)
            'Highest rated: ${_bean(best.first)} (${fmt1.format(avg(best))}★)',
          '${byBean.length} different coffees in total',
        ],
      ));
    }

    // Origins
    final countries = <String>{
      for (final r in roasts)
        if ((r['origin'] as String? ?? '').trim().isNotEmpty)
          (r['origin'] as String).split(',').last.trim()
    };
    if (countries.isNotEmpty) {
      slides.add(_Slide(
        colors: const [Color(0xFF0D47A1), Color(0xFF4FC3F7)],
        icon: Icons.public,
        kicker: 'YOUR PASSPORT',
        big: '${countries.length}',
        title:
            countries.length == 1 ? 'country of origin' : 'countries of origin',
        lines: [countries.take(6).join(' · '), '${roasts.length} bags bought'],
      ));
    }

    // Cafés
    if (visits.isNotEmpty) {
      final byCafe = <String, List<Map<String, dynamic>>>{};
      for (final v in visits) {
        final c = (v['cafe'] as String? ?? '').trim();
        if (c.isNotEmpty) byCafe.putIfAbsent(c, () => []).add(v);
      }
      final fav = byCafe.entries.isEmpty
          ? null
          : byCafe.entries
              .reduce((a, b) => a.value.length >= b.value.length ? a : b);
      final cities = {
        for (final v in visits)
          if ((v['city'] as String? ?? '').trim().isNotEmpty)
            (v['city'] as String).trim()
      };
      slides.add(_Slide(
        colors: const [Color(0xFF004D40), Color(0xFF4DB6AC)],
        icon: Icons.storefront,
        kicker: 'OUT AND ABOUT',
        big: '${visits.length}',
        title: visits.length == 1 ? 'café visit' : 'café visits',
        lines: [
          if (fav != null) 'Favourite spot: ${fav.key} (${fav.value.length}×)',
          if (cities.isNotEmpty)
            '${cities.length} ${cities.length == 1 ? 'city' : 'cities'}',
        ],
      ));
    }

    // Taste
    final tags = <String, int>{};
    for (final s in shots) {
      final t = (s['taste_tag'] as String? ?? '').trim();
      if (t.isNotEmpty) tags[t] = (tags[t] ?? 0) + 1;
    }
    if (tags.isNotEmpty) {
      final tagged = tags.values.reduce((a, b) => a + b);
      final balanced = tags['Balanced'] ?? 0;
      final top = tags.entries.reduce((a, b) => a.value >= b.value ? a : b);
      slides.add(_Slide(
        colors: const [Color(0xFFF57F17), Color(0xFFFFD54F)],
        icon: Icons.tune,
        kicker: 'DIALED IN',
        big: '${(balanced * 100 / tagged).round()}%',
        title: 'of tasted shots were balanced',
        lines: ['Most common result: ${top.key} (${top.value}×)'],
      ));
    }

    // Rhythm
    final all = [...shots, ...visits]
        .map((r) => DateTime.tryParse(r['date'] ?? ''))
        .whereType<DateTime>()
        .toList();
    if (all.isNotEmpty) {
      final wd = List.filled(7, 0), hr = List.filled(24, 0);
      final perDay = <String, int>{};
      for (final d in all) {
        wd[d.weekday - 1]++;
        hr[d.hour]++;
        final k = DateFormat('yyyy-MM-dd').format(d);
        perDay[k] = (perDay[k] ?? 0) + 1;
      }
      int argmax(List<int> l) => l.indexOf(l.reduce((a, b) => a > b ? a : b));
      final h = argmax(hr);
      final peak = perDay.entries.reduce((a, b) => a.value >= b.value ? a : b);
      slides.add(_Slide(
        colors: const [Color(0xFF263238), Color(0xFF78909C)],
        icon: Icons.schedule,
        kicker: "YOU'RE A",
        big: DateFormat('ha').format(DateTime(2000, 1, 1, h)).toLowerCase(),
        title: 'coffee person',
        lines: [
          'Busiest day: ${DateFormat('EEEE').format(DateTime(2024, 1, 1 + argmax(wd)))}s',
          'Record: ${peak.value} coffees on ${DateFormat('d MMMM').format(DateTime.parse(peak.key))}',
        ],
      ));
    }

    // Money
    final spent = roasts
        .map((r) => (r['price'] as num?)?.toDouble())
        .whereType<double>()
        .fold<double>(0, (a, b) => a + b);
    if (spent > 0) {
      slides.add(_Slide(
        colors: const [Color(0xFF33691E), Color(0xFFAED581)],
        icon: Icons.euro,
        kicker: 'ON BEANS YOU SPENT',
        big: '€${spent.round()}',
        title: 'this year',
        lines: [
          if (shots.isNotEmpty)
            '≈ €${(spent / shots.length).toStringAsFixed(2)} per home shot',
          'About the price of ${(spent / 3.5).round()} café flat whites',
        ],
      ));
    }

    // Summary
    slides.add(_Slide(
      colors: const [Color(0xFF3E2723), Color(0xFFD7CCC8)],
      icon: Icons.favorite,
      kicker: 'THAT WAS $y',
      big: '$total ☕',
      title: 'Thanks for brewing with Barista Log',
      lines: [
        '${shots.length} home shots · ${visits.length} café visits',
        if (countries.isNotEmpty) '${countries.length} origins explored',
      ],
    ));
    _finish(slides);
  }

  void _finish(List<_Slide> s) {
    if (!mounted) return;
    setState(() {
      _slides = s;
      _loading = false;
    });
  }

  void _next() {
    if (_page < _slides.length - 1) {
      _pager.nextPage(
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  void _prev() {
    if (_page > 0) {
      _pager.previousPage(
          duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      final boundary =
          _shotKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final file =
          File('${dir.path}/barista_wrapped_${widget.year}_$_page.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      await Share.shareXFiles([XFile(file.path)],
          text: 'My ${widget.year} in coffee — Barista Log Wrapped');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text("Couldn't share: $e")));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : Stack(children: [
              PageView.builder(
                controller: _pager,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => GestureDetector(
                  onTapUp: (d) =>
                      d.localPosition.dx < MediaQuery.of(context).size.width / 3
                          ? _prev()
                          : _next(),
                  child: i == _page
                      ? RepaintBoundary(
                          key: _shotKey, child: _slide(_slides[i]))
                      : _slide(_slides[i]),
                ),
              ),
              // Story progress bars + close
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
                  child: Row(children: [
                    for (var i = 0; i < _slides.length; i++)
                      Expanded(
                        child: Container(
                          height: 3.5,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: i <= _page ? Colors.white : Colors.white30,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ]),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 24,
                child: SafeArea(
                  child: Center(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black87,
                        minimumSize: const Size(160, 48),
                      ),
                      onPressed: _sharing ? null : _share,
                      icon: const Icon(Icons.ios_share),
                      label: Text(_sharing ? 'Preparing…' : 'Share this card'),
                    ),
                  ),
                ),
              ),
            ]),
    );
  }

  Widget _slide(_Slide s) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: s.colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(28, 90, 28, 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(s.icon, color: Colors.white, size: 44),
            const SizedBox(height: 24),
            Text(s.kicker,
                style: const TextStyle(
                    color: Colors.white70,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(s.big,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 84,
                      height: 1.05,
                      fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 4),
            Text(s.title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 24),
            for (final l in s.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(l,
                    style: const TextStyle(color: Colors.white, fontSize: 17)),
              ),
            const Spacer(),
            const Text('Barista Log',
                style: TextStyle(
                    color: Colors.white60, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}
