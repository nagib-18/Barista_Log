import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../db_helper.dart';
import '../theme.dart';

/// One country outline from assets/geo/countries.json (Natural Earth 1:110m).
class _Country {
  final String name;
  final Set<String> aliases;
  final List<List<List<double>>> polygons; // [polygon][ring][x,y,x,y…]
  final List<List<List<LatLng>>> rings; // [polygon][ring][points]
  _Country(this.name, this.aliases, this.polygons, this.rings);

  bool contains(double lat, double lng) {
    for (final poly in polygons) {
      if (poly.isEmpty || !_inRing(poly.first, lng, lat)) continue;
      var inHole = false;
      for (final hole in poly.skip(1)) {
        if (_inRing(hole, lng, lat)) inHole = true;
      }
      if (!inHole) return true;
    }
    return false;
  }

  static bool _inRing(List<double> r, double x, double y) {
    var inside = false;
    final n = r.length ~/ 2;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final xi = r[i * 2], yi = r[i * 2 + 1];
      final xj = r[j * 2], yj = r[j * 2 + 1];
      if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }
}

/// Beans grouped by where they come from.
class _Origin {
  final String label;
  final String? country;
  final List<Map<String, dynamic>> roasts = [];
  final List<Map<String, dynamic>> shots = [];
  double latSum = 0, lngSum = 0;
  _Origin(this.label, this.country);

  LatLng get point => LatLng(latSum / roasts.length, lngSum / roasts.length);

  double? get rating {
    final s =
        shots.map((e) => (e['rating'] as num?)?.toDouble()).whereType<double>();
    if (s.isNotEmpty) return s.reduce((a, b) => a + b) / s.length;
    final r = roasts
        .map((e) => (e['rating'] as num?)?.toDouble())
        .whereType<double>();
    return r.isEmpty ? null : r.reduce((a, b) => a + b) / r.length;
  }
}

class MapPage extends StatefulWidget {
  const MapPage({super.key});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  static List<_Country>? _countriesCache;

  List<_Country> _countries = [];
  List<_Origin> _origins = [];
  Map<String, ({int beans, double? rating})> _byCountry = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static Future<List<_Country>> _loadCountries() async {
    if (_countriesCache != null) return _countriesCache!;
    final raw =
        jsonDecode(await rootBundle.loadString('assets/geo/countries.json'))
            as List;
    _countriesCache = [
      for (final c in raw)
        () {
          final polys = <List<List<double>>>[];
          final rings = <List<List<LatLng>>>[];
          for (final poly in c['p'] as List) {
            final pf = <List<double>>[];
            final pr = <List<LatLng>>[];
            for (final ring in poly as List) {
              final flat = <double>[];
              final pts = <LatLng>[];
              for (final xy in ring as List) {
                final x = (xy[0] as num).toDouble(),
                    y = (xy[1] as num).toDouble();
                flat
                  ..add(x)
                  ..add(y);
                pts.add(LatLng(y, x));
              }
              pf.add(flat);
              pr.add(pts);
            }
            polys.add(pf);
            rings.add(pr);
          }
          return _Country(
            c['n'] as String,
            {
              for (final k in ['n', 'l', 'a']) (c[k] as String).toLowerCase()
            },
            polys,
            rings,
          );
        }()
    ];
    return _countriesCache!;
  }

  static String _key(dynamic brand, dynamic blend) =>
      '${(brand ?? '').toString().trim().toLowerCase()}|'
      '${(blend ?? '').toString().trim().toLowerCase()}';

  Future<void> _load() async {
    final countries = await _loadCountries();
    final roasts = await DatabaseHelper.instance.getRoastsWithCoords();
    final shots = await DatabaseHelper.instance.getHomeLogs();

    String? countryOf(Map<String, dynamic> r) {
      final lat = (r['origin_lat'] as num).toDouble();
      final lng = (r['origin_lng'] as num).toDouble();
      for (final c in countries) {
        if (c.contains(lat, lng)) return c.name;
      }
      // Fallback: last part of "Region, Country".
      final last =
          (r['origin'] as String? ?? '').split(',').last.trim().toLowerCase();
      for (final c in countries) {
        if (c.aliases.contains(last)) return c.name;
      }
      return null;
    }

    final shotsByRoast = <int, List<Map<String, dynamic>>>{};
    final shotsByName = <String, List<Map<String, dynamic>>>{};
    for (final s in shots) {
      if (s['roast_id'] is int) {
        shotsByRoast.putIfAbsent(s['roast_id'] as int, () => []).add(s);
      } else {
        shotsByName.putIfAbsent(_key(s['brand'], s['blend']), () => []).add(s);
      }
    }

    final origins = <String, _Origin>{};
    for (final r in roasts) {
      final label = (r['origin'] as String? ?? '').trim();
      final o = origins.putIfAbsent(
          label.toLowerCase(), () => _Origin(label, countryOf(r)));
      o.roasts.add(r);
      o.latSum += (r['origin_lat'] as num).toDouble();
      o.lngSum += (r['origin_lng'] as num).toDouble();
      for (final s in [
        ...?shotsByRoast[r['id']],
        ...?shotsByName[_key(r['brand'], r['blend'])],
      ]) {
        // A repeat bag of the same coffee must not count its shots twice.
        if (!o.shots.any((x) => x['id'] == s['id'])) o.shots.add(s);
      }
    }

    final byCountry = <String, ({int beans, double? rating})>{};
    final grouped = <String, List<_Origin>>{};
    for (final o in origins.values) {
      if (o.country != null) grouped.putIfAbsent(o.country!, () => []).add(o);
    }
    grouped.forEach((country, os) {
      final ratings = os.map((o) => o.rating).whereType<double>();
      byCountry[country] = (
        beans: os.fold(0, (s, o) => s + o.roasts.length),
        rating: ratings.isEmpty
            ? null
            : ratings.reduce((a, b) => a + b) / ratings.length,
      );
    });

    if (!mounted) return;
    setState(() {
      _countries = countries;
      _origins = origins.values.toList();
      _byCountry = byCountry;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Coffee passport')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _origins.isEmpty
              ? _empty()
              : Stack(children: [
                  _map(),
                  Positioned(
                      left: 12, right: 12, top: 12, child: _statsStrip()),
                  Positioned(left: 12, bottom: 28, child: _legend()),
                ]),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.public,
                size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            const Text('Your passport is empty',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              'Add a roast with an Origin (e.g. "Guji, Ethiopia") and it gets '
              'stamped here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600]),
            ),
          ]),
        ),
      );

  Widget _map() {
    final maxBeans =
        _byCountry.values.fold<int>(1, (m, c) => c.beans > m ? c.beans : m);
    final points = _origins.map((o) => o.point).toList();
    final labelStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: const Color(0xFF3E2723));
    final maxShots = _origins.fold<int>(
        1, (m, o) => o.shots.length > m ? o.shots.length : m);

    // The whole map is drawn from the bundled country outlines: no tile
    // server, no API key, works offline.
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.fromLTRB(48, 110, 48, 80),
          maxZoom: points.length == 1 ? 4 : 5,
        ),
        minZoom: 1,
        maxZoom: 6, // outlines are 1:110m, they get blocky beyond this
        backgroundColor: const Color(0xFFDCEBF2), // sea
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        // Land
        PolygonLayer(polygons: [
          for (final c in _countries)
            if (c.name != 'Antarctica')
              for (final rings in c.rings)
                Polygon(
                  points: rings.first,
                  holePointsList: rings.length > 1 ? rings.sublist(1) : null,
                  color: const Color(0xFFF7F3EF),
                  borderColor: const Color(0xFFD7CCC8),
                  borderStrokeWidth: .6,
                ),
        ]),
        // The coffee belt: between the tropics, where coffee grows.
        PolygonLayer(polygons: [
          Polygon(
            points: const [
              LatLng(23.44, -180),
              LatLng(23.44, 180),
              LatLng(-23.44, 180),
              LatLng(-23.44, -180),
            ],
            color: const Color(0xFFFFB300).withValues(alpha: .08),
            borderColor: const Color(0xFFFFB300).withValues(alpha: .45),
            borderStrokeWidth: 1,
          ),
        ]),
        // Countries you've had beans from, darker = more bags, with names.
        PolygonLayer(polygons: [
          for (final c in _countries)
            if (_byCountry[c.name] != null)
              for (final rings in c.rings)
                Polygon(
                  points: rings.first,
                  holePointsList: rings.length > 1 ? rings.sublist(1) : null,
                  color: AppTheme.seed.withValues(
                      alpha: .25 + .45 * _byCountry[c.name]!.beans / maxBeans),
                  borderColor: AppTheme.seed,
                  borderStrokeWidth: 1.2,
                  // Label only the biggest part of the country.
                  label: identical(rings, _largest(c.rings)) ? c.name : null,
                  labelPlacement: PolygonLabelPlacement.polylabel,
                  labelStyle: labelStyle,
                ),
        ]),
        MarkerLayer(markers: [
          for (final o in _origins)
            () {
              final size = 22.0 + 12 * o.shots.length / maxShots;
              return Marker(
                point: o.point,
                width: size,
                height: size,
                child: GestureDetector(
                  onTap: () => _showOrigin(o),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.ratingColor(o.rating),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: const [
                        BoxShadow(
                            color: Colors.black26,
                            blurRadius: 6,
                            offset: Offset(0, 2)),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: o.roasts.length > 1
                        ? Text('${o.roasts.length}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800))
                        : const Icon(Icons.coffee,
                            color: Colors.white, size: 12),
                  ),
                ),
              );
            }()
        ]),
      ],
    );
  }

  static List<List<LatLng>> _largest(List<List<List<LatLng>>> rings) =>
      rings.reduce((a, b) => a.first.length >= b.first.length ? a : b);

  Widget _statsStrip() {
    String? favourite;
    double best = -1;
    _byCountry.forEach((name, c) {
      if (c.rating != null && c.rating! > best) {
        best = c.rating!;
        favourite = name;
      }
    });
    Widget stat(String value, String label) => Expanded(
          child: Column(children: [
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(label,
                style: TextStyle(fontSize: 11, color: Colors.grey[700])),
          ]),
        );
    return DecoratedBox(
      decoration: _floating(18, .95),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Row(children: [
          stat('${_byCountry.length}',
              _byCountry.length == 1 ? 'country' : 'countries'),
          stat('${_origins.length}',
              _origins.length == 1 ? 'origin' : 'origins'),
          if (favourite != null)
            Expanded(
              flex: 2,
              child: Column(children: [
                Text('$favourite ${best.toStringAsFixed(1)}★',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
                Text('favourite',
                    style: TextStyle(fontSize: 11, color: Colors.grey[700])),
              ]),
            ),
        ]),
      ),
    );
  }

  BoxDecoration _floating(double radius, double alpha) => BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 2)),
        ],
      );

  Widget _legend() => DecoratedBox(
        decoration: _floating(12, .92),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('Rating ', style: TextStyle(fontSize: 11)),
            for (final r in [1.0, 2.0, 3.0, 4.0, 5.0])
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                    color: AppTheme.ratingColor(r), shape: BoxShape.circle),
              ),
            const SizedBox(width: 8),
            Container(
              width: 14,
              height: 10,
              color: const Color(0xFFFFB300).withValues(alpha: .25),
            ),
            const Text(' coffee belt', style: TextStyle(fontSize: 11)),
          ]),
        ),
      );

  void _showOrigin(_Origin o) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .5,
        maxChildSize: .9,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(o.label.isEmpty ? 'Unknown origin' : o.label,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              [
                if (o.country != null) o.country!,
                '${o.roasts.length} ${o.roasts.length == 1 ? 'bag' : 'bags'}',
                '${o.shots.length} shots',
                if (o.rating != null) 'avg ${o.rating!.toStringAsFixed(1)}★',
              ].join(' · '),
              style: TextStyle(color: Colors.grey[700]),
            ),
            const SizedBox(height: 12),
            for (final r in o.roasts) _beanTile(r, o),
          ],
        ),
      ),
    );
  }

  Widget _beanTile(Map<String, dynamic> r, _Origin o) {
    final shots = o.shots
        .where((s) =>
            s['roast_id'] == r['id'] ||
            (s['roast_id'] == null &&
                _key(s['brand'], s['blend']) == _key(r['brand'], r['blend'])))
        .toList();
    final ratings =
        shots.map((s) => (s['rating'] as num?)?.toDouble()).whereType<double>();
    final avg = ratings.isEmpty
        ? null
        : ratings.reduce((a, b) => a + b) / ratings.length;
    Map<String, dynamic>? bestShot;
    for (final s in shots) {
      if (s['weight_in'] == null) continue;
      if (bestShot == null ||
          ((s['rating'] as num?) ?? 0) > ((bestShot['rating'] as num?) ?? 0)) {
        bestShot = s;
      }
    }
    final flavors = ((r['flavor_profile'] as String?) ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final bagRating = (r['rating'] as num?)?.toDouble();
    String n(dynamic v) => v is num ? v.toStringAsFixed(1) : '?';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${r['brand'] ?? ''} – ${r['blend'] ?? ''}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 15)),
            ),
            if ((avg ?? bagRating) != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.ratingColor(avg ?? bagRating),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${(avg ?? bagRating)!.toStringAsFixed(1)}★',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
              ),
          ]),
          const SizedBox(height: 4),
          Text(
            [
              if ((r['region'] as String?)?.isNotEmpty == true) r['region'],
              '${shots.length} shots',
              if (bagRating != null) 'bag ${bagRating.toStringAsFixed(1)}★',
              if (r['archived'] == 1) 'finished',
            ].join(' · '),
            style: TextStyle(color: Colors.grey[700], fontSize: 13),
          ),
          if (flavors.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in flavors)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(f, style: const TextStyle(fontSize: 12)),
                ),
            ]),
          ],
          if (bestShot != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Icons.emoji_events_outlined, size: 16),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Best: ${n(bestShot['weight_in'])} → ${n(bestShot['weight_out'])} g'
                  '${bestShot['shot_time'] != null ? ' · ${bestShot['shot_time']} s' : ''}'
                  '${(bestShot['grind_setting'] ?? '').toString().isNotEmpty ? ' · grind ${bestShot['grind_setting']}' : ''}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ]),
          ],
        ]),
      ),
    );
  }
}
