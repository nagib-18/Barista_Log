import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../db_helper.dart';
import '../mistral_service.dart';
import '../theme.dart';
import '../today_service.dart';

const _tasteTags = [
  'Sour',
  'Slightly Sour',
  'Balanced',
  'Slightly Bitter',
  'Bitter'
];

const _dialInSuggestions = {
  'Sour': ['Grind finer', 'Increase dose', 'Extend time', 'Raise temp'],
  'Slightly Sour': ['Grind slightly finer', 'Add 0.5g dose', 'Extend by 2s'],
  'Balanced': ['Recipe locked in', 'Save as reference'],
  'Slightly Bitter': [
    'Grind slightly coarser',
    'Reduce dose by 0.5g',
    'Shorten by 2s'
  ],
  'Bitter': ['Grind coarser', 'Reduce dose', 'Shorten time', 'Lower temp'],
};

class EspressoInPage extends StatefulWidget {
  const EspressoInPage({super.key});
  @override
  State<EspressoInPage> createState() => _EspressoInPageState();
}

class _EspressoInPageState extends State<EspressoInPage> {
  final shotCtrl = TextEditingController();
  final brandCtrl = TextEditingController();
  final blendCtrl = TextEditingController();
  final reviewCtrl = TextEditingController();
  final weightInCtrl = TextEditingController();
  final weightOutCtrl = TextEditingController();
  final grindCtrl = TextEditingController();
  final brewTempCtrl = TextEditingController();
  final shotTimeCtrl = TextEditingController();

  double _rating = 3.0;
  double? _ratio;
  String? _tasteTag;
  int? _selectedRoastId;
  List<Map<String, dynamic>> logs = [];
  List<Map<String, dynamic>> roasts = [];
  List<String> _shotTypes = ['Espresso'];
  bool _customShotType = false;
  Map<String, dynamic>? _bestShot;
  String? _lastGrind; // fallback when the best shot has no grind recorded

  @override
  void initState() {
    super.initState();
    _loadDefaultTemp();
    _refresh();
  }

  @override
  void dispose() {
    shotCtrl.dispose();
    brandCtrl.dispose();
    blendCtrl.dispose();
    reviewCtrl.dispose();
    weightInCtrl.dispose();
    weightOutCtrl.dispose();
    grindCtrl.dispose();
    brewTempCtrl.dispose();
    shotTimeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDefaultTemp() async {
    final t = await DatabaseHelper.instance.getSetting('default_brew_temp');
    if (!mounted) return;
    brewTempCtrl.text = t ?? '93';
  }

  Future<void> _refresh() async {
    final data = await DatabaseHelper.instance.getHomeLogs();
    final roastData = await DatabaseHelper.instance.getActiveRoasts();
    final types = await DatabaseHelper.instance.getTopShotTypes(5);
    if (!mounted) return;
    setState(() {
      logs = data;
      roasts = roastData;
      _shotTypes = [
        ...types,
        if (!types.any((t) => t.toLowerCase() == 'espresso')) 'Espresso',
      ];
      // Pre-select the usual drink so logging is one tap less.
      if (shotCtrl.text.isEmpty) shotCtrl.text = _shotTypes.first;
    });
  }

  /// Recipe memory: best previous shot of the selected / typed bean.
  Future<void> _lookupBest([String? _]) async {
    final db = DatabaseHelper.instance;
    final best = await db.getBestShot(
      roastId: _selectedRoastId,
      brand: brandCtrl.text,
      blend: blendCtrl.text,
    );
    final lastGrind = await db.getLastGrind(
      roastId: _selectedRoastId,
      brand: brandCtrl.text,
      blend: blendCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _bestShot = best;
      _lastGrind = lastGrind;
    });
  }

  void _useRecipe(Map<String, dynamic> s) {
    String f(dynamic v) => v is num
        ? (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString())
        : '';
    // Only what you set before pulling the shot. Yield and time are results
    // that differ every shot, so they stay empty (shown as a target instead).
    if (s['weight_in'] != null) weightInCtrl.text = f(s['weight_in']);
    final grind = _grindFor(s);
    if (grind != null) grindCtrl.text = grind;
    if (s['brew_temp'] != null) brewTempCtrl.text = f(s['brew_temp']);
    if ((s['shot'] ?? '').toString().isNotEmpty) {
      shotCtrl.text = s['shot'].toString();
    }
    _calcRatio();
    final target = _target(s);
    _snack(target == null
        ? 'Dose, grind and temp filled in.'
        : 'Dose, grind and temp filled in — $target.');
  }

  void _calcRatio() {
    final wIn = double.tryParse(weightInCtrl.text);
    final wOut = double.tryParse(weightOutCtrl.text);
    setState(() {
      _ratio = (wIn != null && wIn > 0 && wOut != null && wOut > 0)
          ? wOut / wIn
          : null;
    });
  }

  void _addCoffee() async {
    if (shotCtrl.text.isEmpty) {
      _snack("Shot type is required!");
      return;
    }

    final wIn = double.tryParse(weightInCtrl.text);
    final wOut = double.tryParse(weightOutCtrl.text);
    final brewTemp = double.tryParse(brewTempCtrl.text);
    final shotTimeSec =
        double.tryParse(shotTimeCtrl.text.replaceAll(',', '.'))?.round();
    double? ratio;
    if (wIn != null && wIn > 0 && wOut != null && wOut > 0) {
      ratio = wOut / wIn;
    }

    try {
      await DatabaseHelper.instance.insertHome({
        'shot': shotCtrl.text.trim(),
        'brand': brandCtrl.text,
        'blend': blendCtrl.text,
        'review': reviewCtrl.text,
        'rating': _rating,
        'date': DateTime.now().toIso8601String(),
        'weight_in': wIn,
        'weight_out': wOut,
        'ratio': ratio,
        'roast_id': _selectedRoastId,
        'shot_time': shotTimeSec,
        'grind_setting':
            grindCtrl.text.trim().isNotEmpty ? grindCtrl.text.trim() : null,
        'brew_temp': brewTemp,
        'taste_tag': _tasteTag,
      });

      if (_selectedRoastId != null && wIn != null && wIn > 0) {
        await DatabaseHelper.instance.updateRoastWeight(_selectedRoastId!, wIn);
      }

      final reminderOn =
          await DatabaseHelper.instance.getSetting('cleaning_reminder');
      if (reminderOn != 'false') {
        int count = await DatabaseHelper.instance.getShotsSinceReset();
        if (count > 0 && count % 120 == 0 && mounted) _cleaningAlert(count);
      }

      // Keep the shot type: you usually pull the same drink again.
      brandCtrl.clear();
      blendCtrl.clear();
      reviewCtrl.clear();
      weightInCtrl.clear();
      weightOutCtrl.clear();
      grindCtrl.clear();
      shotTimeCtrl.clear();
      setState(() {
        _rating = 3.0;
        _ratio = null;
        _selectedRoastId = null;
        _tasteTag = null;
        _bestShot = null;
        _lastGrind = null;
        _customShotType = false;
      });
      _loadDefaultTemp();
      _refresh();
      TodayService.refresh();
      _snack("Shot logged!");
    } catch (e) {
      _snack("Error saving shot: $e");
    }
  }

  void _deleteEntry(Map<String, dynamic> item) async {
    if (item['roast_id'] != null && item['weight_in'] != null) {
      await DatabaseHelper.instance.restoreRoastWeight(
        item['roast_id'] as int,
        (item['weight_in'] as num).toDouble(),
      );
    }
    await DatabaseHelper.instance.deleteItem(item['id'], 'home_coffee');
    _refresh();
    TodayService.refresh();
    _snack("Deleted!");
  }

  void _exportCSV() async {
    List<List<dynamic>> rows = [
      [
        "ID",
        "Shot",
        "Brand",
        "Blend",
        "Review",
        "Rating",
        "Weight In",
        "Weight Out",
        "Ratio",
        "Shot Time (s)",
        "Grind Setting",
        "Brew Temp (°C)",
        "Taste Tag",
        "Date"
      ]
    ];
    for (var r in logs) {
      rows.add([
        r['id'],
        r['shot'],
        r['brand'],
        r['blend'],
        r['review'],
        r['rating'],
        r['weight_in'],
        r['weight_out'],
        r['ratio'],
        r['shot_time'],
        r['grind_setting'],
        r['brew_temp'],
        r['taste_tag'],
        r['date'],
      ]);
    }
    final csv = const ListToCsvConverter().convert(rows);
    final dir = await getTemporaryDirectory();
    final path = "${dir.path}/home_coffee_logs.csv";
    await File(path).writeAsString(csv);
    await Share.shareXFiles([XFile(path)], text: 'Home coffee logs');
  }

  Future<void> _analyzeShots() async {
    if (logs.isEmpty) {
      _snack("Log a few shots first.");
      return;
    }
    // If a roast is selected, analyse only shots of that roast.
    final roastId = _selectedRoastId;
    final future = MistralService.analyzeRecentShots(roastId: roastId);
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          const Icon(Icons.auto_awesome, color: Colors.brown),
          const SizedBox(width: 8),
          Expanded(
            child: Text(roastId != null
                ? 'Dial-in advice (this roast)'
                : 'Dial-in advice'),
          ),
        ]),
        content: SizedBox(
          width: double.maxFinite,
          child: FutureBuilder<String>(
            future: future,
            builder: (_, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const SizedBox(
                  height: 120,
                  child: Center(
                      child: CircularProgressIndicator(color: Colors.brown)),
                );
              }
              if (snap.hasError) {
                return Text(
                  snap.error.toString().replaceFirst('Exception: ', ''),
                  style: const TextStyle(color: Colors.red),
                );
              }
              return SingleChildScrollView(
                child: SelectableText(snap.data ?? ''),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Close"),
          ),
        ],
      ),
    );
  }

  void _onRoastSelected(int? id) {
    if (id == null) {
      setState(() {
        _selectedRoastId = null;
        _bestShot = null;
        _lastGrind = null;
      });
      brandCtrl.clear();
      blendCtrl.clear();
      return;
    }
    final roast = roasts.firstWhere((r) => r['id'] == id);
    setState(() => _selectedRoastId = id);
    brandCtrl.text = roast['brand'] ?? '';
    blendCtrl.text = roast['blend'] ?? '';
    _lookupBest();
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  void _cleaningAlert(int count) => showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text("⚠️ CLEAN MACHINE"),
          content: Text(
              "$count shots since last reset.\nTime to clean your machine!"),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("OK"))
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // ── Coffee ──
        SectionCard(
          icon: Icons.inventory_2_outlined,
          title: 'Coffee',
          children: [
            DropdownButtonFormField<int?>(
              value: _selectedRoastId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Bag (optional)'),
              items: [
                const DropdownMenuItem<int?>(
                    value: null, child: Text('No bag selected')),
                ...roasts.map((r) => DropdownMenuItem<int?>(
                      value: r['id'] as int,
                      child: Text(
                          '${r['brand'] ?? ''} – ${r['blend'] ?? ''} (${(r['remaining_weight'] as num?)?.toStringAsFixed(0) ?? '?'} g left)',
                          overflow: TextOverflow.ellipsis),
                    )),
              ],
              onChanged: _onRoastSelected,
            ),
            if (_selectedRoastId == null) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                    child: _field(brandCtrl, 'Brand', onChanged: _lookupBest)),
                const SizedBox(width: 10),
                Expanded(
                    child: _field(blendCtrl, 'Blend', onChanged: _lookupBest)),
              ]),
            ],
            if (_bestShot != null) ...[
              const SizedBox(height: 12),
              _recipeMemory(_bestShot!),
            ],
          ],
        ),

        // ── Recipe ──
        SectionCard(
          icon: Icons.tune,
          title: 'Recipe',
          trailing: _ratio != null
              ? Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text('1 : ${_ratio!.toStringAsFixed(1)}',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: cs.onPrimaryContainer)),
                )
              : null,
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in _shotTypes)
                ChoiceChip(
                  label: Text(t),
                  selected:
                      shotCtrl.text.trim().toLowerCase() == t.toLowerCase(),
                  onSelected: (_) => setState(() => shotCtrl.text = t),
                ),
              ActionChip(
                avatar: const Icon(Icons.edit, size: 16),
                label: const Text('Other'),
                onPressed: () => setState(() {
                  _customShotType = true;
                  shotCtrl.clear();
                }),
              ),
            ]),
            if (_customShotType ||
                (shotCtrl.text.isNotEmpty &&
                    !_shotTypes.any((t) =>
                        t.toLowerCase() ==
                        shotCtrl.text.trim().toLowerCase()))) ...[
              const SizedBox(height: 10),
              _field(shotCtrl, 'Shot type', onChanged: (_) => setState(() {})),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _numField(weightInCtrl, 'Dose', suffix: 'g')),
              const SizedBox(width: 8),
              Expanded(child: _numField(weightOutCtrl, 'Yield', suffix: 'g')),
              const SizedBox(width: 8),
              Expanded(
                child:
                    _numField(shotTimeCtrl, 'Time', suffix: 's', ratio: false),
              ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _field(grindCtrl, 'Grind')),
              const SizedBox(width: 8),
              Expanded(
                child:
                    _numField(brewTempCtrl, 'Temp', suffix: '°C', ratio: false),
              ),
            ]),
          ],
        ),

        // ── Taste ──
        SectionCard(
          icon: Icons.restaurant_outlined,
          title: 'How did it taste?',
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _tasteTags.map((tag) {
                final selected = _tasteTag == tag;
                return ChoiceChip(
                  label: Text(tag),
                  selected: selected,
                  selectedColor: tag == 'Balanced'
                      ? Colors.green[100]
                      : tag.contains('Bitter')
                          ? Colors.orange[100]
                          : Colors.blue[100],
                  onSelected: (_) =>
                      setState(() => _tasteTag = selected ? null : tag),
                );
              }).toList(),
            ),
            if (_tasteTag != null && _tasteTag != 'Balanced') ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final s in _dialInSuggestions[_tasteTag] ?? [])
                  Chip(
                    avatar: Icon(Icons.tips_and_updates,
                        size: 14, color: cs.primary),
                    label: Text(s, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                  ),
              ]),
            ],
            if (_tasteTag == 'Balanced')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 18),
                  const SizedBox(width: 6),
                  Text('Recipe locked in!',
                      style: TextStyle(
                          color: Colors.green[700],
                          fontWeight: FontWeight.bold)),
                ]),
              ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Slider(
                  value: _rating,
                  min: 1,
                  max: 5,
                  divisions: 8,
                  label: _rating.toStringAsFixed(1),
                  onChanged: (v) => setState(() => _rating = v),
                ),
              ),
              Container(
                width: 56,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.ratingColor(_rating),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text('${_rating.toStringAsFixed(1)} ★',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w800)),
              ),
            ]),
            const SizedBox(height: 4),
            _field(reviewCtrl, 'Notes (what did you taste?)'),
          ],
        ),
        const SizedBox(height: 8),

        FilledButton.icon(
          onPressed: _addCoffee,
          icon: const Icon(Icons.check),
          label: const Text('Log shot'),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton.icon(
              onPressed: _analyzeShots,
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: const Text("Analyse last shots"),
            ),
            TextButton.icon(
              onPressed: _exportCSV,
              icon: const Icon(Icons.download, size: 18),
              label: const Text("Export CSV"),
            ),
          ],
        ),
        if (logs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
            child: Text('History',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ...logs.map(_buildLogTile),
      ],
    );
  }

  /// Grind of the best shot, or the last grind used for this bean.
  String? _grindFor(Map<String, dynamic> s) {
    final g = (s['grind_setting'] ?? '').toString().trim();
    if (g.isNotEmpty) return g;
    return (_lastGrind ?? '').isEmpty ? null : _lastGrind;
  }

  /// "aim for 36 g in 26 s" from the best shot's results, if recorded.
  String? _target(Map<String, dynamic> s) {
    final out = s['weight_out'], time = s['shot_time'];
    if (out == null && time == null) return null;
    final g = out is num ? '${out.toStringAsFixed(1)} g' : null;
    final t = time is num ? '${time.round()} s' : null;
    return 'aim for ${[g, t].whereType<String>().join(' in ')}';
  }

  Widget _recipeMemory(Map<String, dynamic> s) {
    final cs = Theme.of(context).colorScheme;
    String n(dynamic v) => v is num ? v.toStringAsFixed(1) : '?';
    // What "Use this" fills in…
    final parts = [
      if (s['weight_in'] != null) '${n(s['weight_in'])} g in',
      if (_grindFor(s) != null)
        'grind ${_grindFor(s)}'
            '${(s['grind_setting'] ?? '').toString().trim().isEmpty ? ' (last used)' : ''}',
      if (s['brew_temp'] != null) '${n(s['brew_temp'])} °C',
    ];
    // …and what that shot produced, as a target only.
    final target = _target(s);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Icon(Icons.emoji_events, color: cs.onTertiaryContainer),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Your best: ${(s['rating'] as num?)?.toStringAsFixed(1) ?? '?'} ★',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: cs.onTertiaryContainer)),
              if (parts.isNotEmpty)
                Text(parts.join(' · '),
                    style: TextStyle(color: cs.onTertiaryContainer)),
              if (target != null)
                Text(target[0].toUpperCase() + target.substring(1),
                    style: TextStyle(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        color: cs.onTertiaryContainer)),
            ],
          ),
        ),
        TextButton(
          onPressed: () => _useRecipe(s),
          child: const Text('Use this'),
        ),
      ]),
    );
  }

  Widget _buildLogTile(Map<String, dynamic> item) {
    final cs = Theme.of(context).colorScheme;
    final date = DateTime.tryParse(item['date'] ?? '');
    final dateStr =
        date != null ? DateFormat('EEE d MMM · HH:mm').format(date) : '';

    String title = [item['brand'], item['blend']]
        .where((s) => s != null && s.toString().isNotEmpty)
        .join(' – ');
    if (title.isEmpty) title = item['shot'] ?? 'Shot';

    String n(dynamic v) => v is num ? v.toStringAsFixed(1) : '?';
    final recipe = [
      if ((item['shot'] ?? '').toString().isNotEmpty) item['shot'],
      if (item['weight_in'] != null || item['weight_out'] != null)
        '${n(item['weight_in'])} → ${n(item['weight_out'])} g'
            '${item['ratio'] != null ? ' (1:${(item['ratio'] as num).toStringAsFixed(1)})' : ''}',
      if (item['shot_time'] != null && (item['shot_time'] as int) > 0)
        '${item['shot_time']} s',
      if ((item['grind_setting'] ?? '').toString().isNotEmpty)
        'grind ${item['grind_setting']}',
    ].join(' · ');
    final rating = (item['rating'] as num?)?.toDouble();
    final review = (item['review'] ?? '').toString().trim();
    final taste = (item['taste_tag'] ?? '').toString().trim();

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: AppTheme.ratingColor(rating),
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: Text(n(rating),
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15)),
                  if (recipe.isNotEmpty)
                    Text(recipe, style: const TextStyle(fontSize: 13)),
                  if (taste.isNotEmpty || review.isNotEmpty)
                    Text(
                      [
                        if (taste.isNotEmpty) taste,
                        if (review.isNotEmpty) '“$review”'
                      ].join(' · '),
                      style:
                          TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                  const SizedBox(height: 2),
                  Text(dateStr,
                      style:
                          TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.delete_outline, color: cs.error),
              onPressed: () => _deleteEntry(item),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label,
          {ValueChanged<String>? onChanged}) =>
      TextField(
        controller: c,
        decoration: InputDecoration(labelText: label),
        onChanged: onChanged,
      );

  Widget _numField(TextEditingController c, String label,
          {String? suffix, bool ratio = true}) =>
      TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, suffixText: suffix),
        onChanged: (_) => ratio ? _calcRatio() : setState(() {}),
      );
}
