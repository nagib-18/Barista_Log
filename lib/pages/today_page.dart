import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../db_helper.dart';
import '../theme.dart';
import '../today_service.dart';
import 'map_page.dart';
import 'wrapped_page.dart';

/// Home tab: today's coffee count, the week at a glance and quick actions.
class TodayPage extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  const TodayPage({super.key, required this.onNavigate});
  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  List<({DateTime day, int home, int out})> _week = [];
  Map<String, dynamic>? _bestRecent;
  Map<String, dynamic>? _lastShot;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    TodayService.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    TodayService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final db = DatabaseHelper.instance;
    final week = await db.getDailyCoffeeCounts(7);
    final recent = await db.getRecentHomeShots(30);
    Map<String, dynamic>? best;
    for (final s in recent) {
      if (s['weight_in'] == null && s['shot_time'] == null) continue;
      final r = (s['rating'] as num?)?.toDouble() ?? 0;
      if (best == null || r > ((best['rating'] as num?)?.toDouble() ?? 0)) {
        best = s;
      }
    }
    if (!mounted) return;
    setState(() {
      _week = week;
      _bestRecent = best;
      _lastShot = recent.isEmpty ? null : recent.first;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final now = DateTime.now();
    final showWrapped = now.month == 12 || now.month == 1;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _hero(),
          const SizedBox(height: 12),
          _quickActions(),
          if (showWrapped) ...[
            const SizedBox(height: 12),
            _wrappedBanner(now.month == 1 ? now.year - 1 : now.year),
          ],
          if (_bestRecent != null) ...[
            const SizedBox(height: 12),
            _recipeCard(_bestRecent!),
          ],
        ],
      ),
    );
  }

  // ── Today count + 7-day bars ──────────────────────────────────────
  Widget _hero() {
    final today = _week.isEmpty ? null : _week.last;
    final total = today == null ? 0 : today.home + today.out;
    final weekTotal = _week.fold<int>(0, (s, d) => s + d.home + d.out);
    final maxDay =
        _week.fold<int>(1, (m, d) => d.home + d.out > m ? d.home + d.out : m);

    String lastLine = 'No shots logged yet';
    if (_lastShot != null) {
      final d = DateTime.tryParse(_lastShot!['date'] ?? '');
      if (d != null) {
        final diff = DateTime.now().difference(d);
        final ago = diff.inMinutes < 60
            ? '${diff.inMinutes} min ago'
            : diff.inHours < 24
                ? '${diff.inHours} h ago'
                : DateFormat('EEE d MMM').format(d);
        lastLine = 'Last shot $ago';
      }
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF4E342E), Color(0xFF8D6E63)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(DateFormat('EEEE, d MMMM').format(DateTime.now()),
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('$total',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 64,
                      height: 1,
                      fontWeight: FontWeight.w800)),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(total == 1 ? 'coffee today' : 'coffees today',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w600)),
                    Text('${today?.home ?? 0} at home · ${today?.out ?? 0} out',
                        style: const TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 86,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < _week.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (_week[i].home + _week[i].out > 0)
                            Text('${_week[i].home + _week[i].out}',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          const SizedBox(height: 2),
                          Container(
                            height: 6 +
                                34 * (_week[i].home + _week[i].out) / maxDay,
                            decoration: BoxDecoration(
                              color: i == _week.length - 1
                                  ? Colors.white
                                  : Colors.white38,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                              DateFormat('E')
                                  .format(_week[i].day)
                                  .substring(0, 1),
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Text('$weekTotal this week',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(lastLine,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ),
          ]),
        ],
      ),
    );
  }

  // ── One-tap actions ───────────────────────────────────────────────
  Widget _quickActions() {
    Widget action(IconData icon, String label, VoidCallback onTap,
        {bool primary = false}) {
      final cs = Theme.of(context).colorScheme;
      return Expanded(
        child: Material(
          color: primary ? AppTheme.seed : cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(children: [
                Icon(icon, color: primary ? Colors.white : cs.primary),
                const SizedBox(height: 6),
                Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: primary ? Colors.white : cs.onSurface)),
              ]),
            ),
          ),
        ),
      );
    }

    return Column(children: [
      Row(children: [
        action(Icons.coffee, 'Log a shot', () => widget.onNavigate(1),
            primary: true),
        const SizedBox(width: 10),
        action(Icons.storefront, 'Café visit', () => widget.onNavigate(2)),
        const SizedBox(width: 10),
        action(Icons.inventory_2, 'Beans', () => widget.onNavigate(3)),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        action(Icons.public, 'Coffee passport', () {
          Navigator.push(
              context, MaterialPageRoute(builder: (_) => const MapPage()));
        }),
        const SizedBox(width: 10),
        action(Icons.auto_awesome, 'Wrapped', () {
          final now = DateTime.now();
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => WrappedPage(
                      year: now.month == 1 ? now.year - 1 : now.year)));
        }),
      ]),
    ]);
  }

  Widget _wrappedBanner(int year) => Material(
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => WrappedPage(year: year))),
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  colors: [Color(0xFFFF7043), Color(0xFF8E24AA)]),
            ),
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const Icon(Icons.celebration, color: Colors.white, size: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your $year in coffee',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800)),
                    const Text('Barista Log Wrapped is ready — tap to play',
                        style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
              const Icon(Icons.play_circle_fill, color: Colors.white, size: 30),
            ]),
          ),
        ),
      );

  Widget _recipeCard(Map<String, dynamic> s) {
    String n(dynamic v, [int d = 1]) => v is num ? v.toStringAsFixed(d) : '–';
    final bean = [s['brand'], s['blend']]
        .where((e) => e != null && e.toString().trim().isNotEmpty)
        .join(' – ');
    final rating = (s['rating'] as num?)?.toDouble();
    return SectionCard(
      icon: Icons.emoji_events_outlined,
      title: 'Your best recent shot',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppTheme.ratingColor(rating),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text('${n(rating)} ★',
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w700)),
      ),
      children: [
        Text(bean.isEmpty ? (s['shot'] ?? 'Shot').toString() : bean,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _pill(Icons.scale, '${n(s['weight_in'])} → ${n(s['weight_out'])} g'),
          if (s['shot_time'] != null) _pill(Icons.timer, '${s['shot_time']} s'),
          if ((s['grind_setting'] ?? '').toString().isNotEmpty)
            _pill(Icons.tune, 'Grind ${s['grind_setting']}'),
          if (s['brew_temp'] != null)
            _pill(Icons.thermostat, '${n(s['brew_temp'])} °C'),
        ]),
      ],
    );
  }

  Widget _pill(IconData icon, String text) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: cs.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: cs.onSecondaryContainer),
        const SizedBox(width: 5),
        Text(text,
            style: TextStyle(
                color: cs.onSecondaryContainer, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
