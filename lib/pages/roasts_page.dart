import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../db_helper.dart';
import '../mistral_service.dart';
import '../theme.dart';
import 'bean_finder_page.dart';
import 'map_page.dart';

class RoastsPage extends StatefulWidget {
  const RoastsPage({super.key});
  @override
  State<RoastsPage> createState() => _RoastsPageState();
}

class _RoastsPageState extends State<RoastsPage> {
  final brandCtrl = TextEditingController();
  final blendCtrl = TextEditingController();
  final weightCtrl = TextEditingController();
  final priceCtrl = TextEditingController();
  final notesCtrl = TextEditingController();
  final regionCtrl = TextEditingController();
  final originCtrl = TextEditingController();
  double _rating = 3.0;
  List<String> _flavorTags = [];
  final flavorInputCtrl = TextEditingController();
  List<Map<String, dynamic>> roasts = [];
  List<Map<String, dynamic>> _finished = [];
  bool _showFinished = false;
  bool _scanning = false;
  bool _showForm = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    brandCtrl.dispose();
    blendCtrl.dispose();
    weightCtrl.dispose();
    priceCtrl.dispose();
    notesCtrl.dispose();
    regionCtrl.dispose();
    originCtrl.dispose();
    flavorInputCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final data = await DatabaseHelper.instance.getShelfRoasts();
    final finished = await DatabaseHelper.instance.getFinishedRoasts();
    if (!mounted) return;
    setState(() {
      roasts = data;
      _finished = finished;
    });
  }

  Future<(double, double)?> _geocode(String query) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': query,
        'format': 'json',
        'limit': '1',
      });
      final res = await http.get(uri, headers: {
        'User-Agent': 'BaristaLog/1.0 (nagib.nb995@gmail.com)'
      }).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as List;
        if (data.isNotEmpty) {
          return (
            double.parse(data[0]['lat'] as String),
            double.parse(data[0]['lon'] as String),
          );
        }
      }
    } catch (_) {}
    return null;
  }

  void _addFlavor() {
    final v = flavorInputCtrl.text.trim();
    if (v.isEmpty) return;
    setState(() => _flavorTags.add(v));
    flavorInputCtrl.clear();
  }

  // ── AI bag scanner ──────────────────────────────────────────────────
  Future<void> _scanBag() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera, color: Colors.brown),
              title: const Text('Take a photo of the bag'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: Colors.brown),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    final XFile? photo;
    try {
      // Downscaled + JPEG-compressed: small upload, still readable labels.
      photo = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1540,
        maxHeight: 1540,
        imageQuality: 85,
      );
    } catch (e) {
      _snack(
          "Couldn't open ${source == ImageSource.camera ? 'camera' : 'gallery'}: $e");
      return;
    }
    if (photo == null) return;

    setState(() => _scanning = true);
    try {
      final bytes = await photo.readAsBytes();
      final name = photo.name.toLowerCase();
      final mime = name.endsWith('.png')
          ? 'image/png'
          : name.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      final r = await MistralService.scanCoffeeBag(bytes, mimeType: mime);
      if (!mounted) return;
      _fillForm(r);
      setState(() => _showForm = true);
      _snack("Form filled from photo — check it, then tap Add Roast.");
    } catch (e) {
      _snack(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  /// Fills only the fields the scan found; never saves by itself.
  void _fillForm(BagScanResult r) {
    String fmt(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
    if (r.brand != null) brandCtrl.text = r.brand!;
    if (r.blend != null) blendCtrl.text = r.blend!;
    if (r.origin != null) originCtrl.text = r.origin!;
    if (r.region != null) regionCtrl.text = r.region!;
    if (r.notes != null) notesCtrl.text = r.notes!;
    if (r.weightG != null && r.weightG! > 0) weightCtrl.text = fmt(r.weightG!);
    if (r.priceEur != null && r.priceEur! > 0) {
      priceCtrl.text = fmt(r.priceEur!);
    }
    setState(() {
      for (final f in r.flavors) {
        if (!_flavorTags.any((t) => t.toLowerCase() == f.toLowerCase())) {
          _flavorTags.add(f);
        }
      }
    });
  }

  void _addRoast() async {
    if (brandCtrl.text.isEmpty && blendCtrl.text.isEmpty) {
      _snack("Enter brand or blend name!");
      return;
    }
    final weight = double.tryParse(weightCtrl.text) ?? 0;
    final price = double.tryParse(priceCtrl.text);
    final originText = originCtrl.text.trim();

    // Geocode origin in background — non-blocking
    double? lat, lng;
    if (originText.isNotEmpty) {
      final coords = await _geocode(originText);
      if (coords != null) {
        lat = coords.$1;
        lng = coords.$2;
      }
    }

    try {
      await DatabaseHelper.instance.insertRoast({
        'brand': brandCtrl.text,
        'blend': blendCtrl.text,
        'rating': _rating,
        'notes': notesCtrl.text,
        'date': DateTime.now().toIso8601String(),
        'total_weight': weight,
        'remaining_weight': weight,
        'region': regionCtrl.text,
        'flavor_profile': _flavorTags.join(','),
        'price': price,
        'origin': originText.isNotEmpty ? originText : null,
        'origin_lat': lat,
        'origin_lng': lng,
      });
      brandCtrl.clear();
      blendCtrl.clear();
      weightCtrl.clear();
      priceCtrl.clear();
      notesCtrl.clear();
      regionCtrl.clear();
      originCtrl.clear();
      flavorInputCtrl.clear();
      setState(() {
        _rating = 3.0;
        _flavorTags = [];
        _showForm = false;
      });
      _refresh();
      if (originText.isNotEmpty && lat == null) {
        _snack("Roast added! (Origin not geocoded — check spelling)");
      } else {
        _snack("Roast added!");
      }
    } catch (e) {
      _snack("Error adding roast: $e");
    }
  }

  /// Finishing hides a bag from the shelf and the shot dropdown but keeps
  /// it (and its shots) for the coffee passport, stats and AI.
  Future<void> _setFinished(Map<String, dynamic> r, bool finished) async {
    final id = r['id'] as int;
    await DatabaseHelper.instance.setRoastFinished(id, finished);
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(finished
          ? '${r['blend'] ?? 'Bag'} finished — still in your passport'
          : '${r['blend'] ?? 'Bag'} is back on the shelf'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await DatabaseHelper.instance.setRoastFinished(id, !finished);
          _refresh();
        },
      ),
    ));
  }

  void _editRating(Map<String, dynamic> roast) {
    double tempRating = (roast['rating'] as num?)?.toDouble() ?? 3.0;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
              'Rate: ${roast['brand'] ?? ''} \u2013 ${roast['blend'] ?? ''}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Slider(
                value: tempRating,
                min: 1,
                max: 5,
                divisions: 8,
                label: tempRating.toStringAsFixed(1),
                onChanged: (v) => setDialogState(() => tempRating = v),
                activeColor: Colors.brown,
              ),
              Text(
                '${tempRating.toStringAsFixed(1)} / 5',
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () async {
                await DatabaseHelper.instance
                    .updateRoastRating(roast['id'] as int, tempRating);
                if (ctx.mounted) Navigator.pop(ctx);
                _refresh();
                _snack("Rating updated!");
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.brown),
              child: const Text("Save", style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  void _editNotes(Map<String, dynamic> roast) {
    final notesEditCtrl = TextEditingController(text: roast['notes'] ?? '');
    final regionEditCtrl = TextEditingController(text: roast['region'] ?? '');
    final existingFlavors = ((roast['flavor_profile'] as String?) ?? '')
        .split(',')
        .where((s) => s.isNotEmpty)
        .toList();
    List<String> tempFlavors = List.from(existingFlavors);
    final flavorEdit = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
              'Edit: ${roast['brand'] ?? ''} \u2013 ${roast['blend'] ?? ''}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: regionEditCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Region', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: notesEditCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Notes', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                const Text('Flavor Profile',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: tempFlavors
                      .map((f) => Chip(
                            label: Text(f),
                            onDeleted: () =>
                                setDialogState(() => tempFlavors.remove(f)),
                          ))
                      .toList(),
                ),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: flavorEdit,
                      decoration: const InputDecoration(
                          hintText: 'Add flavor note',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.add, color: Colors.brown),
                    onPressed: () {
                      final v = flavorEdit.text.trim();
                      if (v.isNotEmpty) {
                        setDialogState(() => tempFlavors.add(v));
                        flavorEdit.clear();
                      }
                    },
                  ),
                ]),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("Cancel")),
            ElevatedButton(
              onPressed: () async {
                await DatabaseHelper.instance.updateRoastDetails(
                  roast['id'] as int,
                  {
                    'notes': notesEditCtrl.text,
                    'region': regionEditCtrl.text,
                    'flavor_profile': tempFlavors.join(','),
                  },
                );
                if (ctx.mounted) Navigator.pop(ctx);
                _refresh();
                _snack("Updated!");
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.brown),
              child: const Text("Save", style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // ── Add a bag: scan first, manual as fallback ──
        Row(children: [
          Expanded(
            flex: 3,
            child: FilledButton.icon(
              onPressed: _scanning ? null : _scanBag,
              icon: _scanning
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.document_scanner),
              label: Text(_scanning ? 'Reading…' : 'Scan bag'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: OutlinedButton.icon(
              onPressed: () => setState(() => _showForm = !_showForm),
              icon: Icon(_showForm ? Icons.close : Icons.edit_outlined),
              label: Text(_showForm ? 'Close' : 'Manual'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 200),
          crossFadeState:
              _showForm ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          firstChild: const SizedBox(width: double.infinity),
          secondChild: _form(),
        ),

        // ── Explore ──
        Row(children: [
          Expanded(
            child: _exploreTile(
              Icons.travel_explore,
              'Find new beans',
              'AI picks for your taste',
              () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const BeanFinderPage())),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _exploreTile(
              Icons.public,
              'Coffee passport',
              'Where your beans are from',
              () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const MapPage())),
            ),
          ),
        ]),

        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
          child: Text('Your bags',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ),
        if (roasts.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 32),
            child: Center(
              child: Text(
                  _finished.isEmpty
                      ? "No bags yet.\nScan your first bag of coffee above!"
                      : "All bags finished.\nTime for a new one!",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant)),
            ),
          ),
        ...roasts.map(_buildRoastTile),

        // Finished bags: out of the way, but never deleted.
        if (_finished.isNotEmpty) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => setState(() => _showFinished = !_showFinished),
            icon: Icon(_showFinished ? Icons.expand_less : Icons.expand_more),
            label: Text('Finished bags (${_finished.length})'),
          ),
          if (_showFinished)
            ..._finished
                .map((r) => Opacity(opacity: .65, child: _buildRoastTile(r))),
        ],
      ],
    );
  }

  Widget _exploreTile(
      IconData icon, String title, String sub, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.secondaryContainer,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: cs.onSecondaryContainer),
              const SizedBox(height: 8),
              Text(title,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: cs.onSecondaryContainer)),
              Text(sub,
                  style:
                      TextStyle(fontSize: 12, color: cs.onSecondaryContainer)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _form() => SectionCard(
        icon: Icons.add_box_outlined,
        title: 'New bag',
        children: [
          Row(children: [
            Expanded(child: _field(brandCtrl, 'Brand')),
            const SizedBox(width: 10),
            Expanded(child: _field(blendCtrl, 'Blend')),
          ]),
          Row(children: [
            Expanded(child: _field(originCtrl, 'Origin (Region, Country)')),
            const SizedBox(width: 10),
            Expanded(child: _field(regionCtrl, 'Region')),
          ]),
          Row(children: [
            Expanded(child: _numField(weightCtrl, 'Weight (g)')),
            const SizedBox(width: 10),
            Expanded(child: _numField(priceCtrl, 'Price (€)')),
          ]),
          _field(notesCtrl, 'Notes'),
          Row(children: [
            Expanded(
              child: TextField(
                controller: flavorInputCtrl,
                decoration:
                    const InputDecoration(labelText: 'Add flavour note'),
                onSubmitted: (_) => _addFlavor(),
              ),
            ),
            IconButton.filledTonal(
              icon: const Icon(Icons.add),
              onPressed: _addFlavor,
            ),
          ]),
          if (_flavorTags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _flavorTags
                    .map((f) => Chip(
                          label: Text(f),
                          onDeleted: () =>
                              setState(() => _flavorTags.remove(f)),
                        ))
                    .toList(),
              ),
            ),
          const SizedBox(height: 4),
          Row(children: [
            const Text("Rating"),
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
            Text('${_rating.toStringAsFixed(1)} ★',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _addRoast,
              icon: const Icon(Icons.check),
              label: const Text("Add Roast"),
            ),
          ),
        ],
      );

  Widget _buildRoastTile(Map<String, dynamic> r) {
    final cs = Theme.of(context).colorScheme;
    final date = DateTime.tryParse(r['date'] ?? '');
    final dateStr = date != null ? DateFormat('d MMM yyyy').format(date) : '';
    final remaining = (r['remaining_weight'] as num?)?.toDouble() ?? 0;
    final total = (r['total_weight'] as num?)?.toDouble() ?? 0;
    final frac = total > 0 ? (remaining / total).clamp(0.0, 1.0) : 0.0;
    final rating = (r['rating'] as num?)?.toDouble();
    final flavors = ((r['flavor_profile'] as String?) ?? '')
        .split(',')
        .where((s) => s.isNotEmpty)
        .toList();

    // Cost per gram → estimated cost per shot (assuming ~18g dose)
    String? costInfo;
    final price = (r['price'] as num?)?.toDouble();
    if (price != null && price > 0 && total > 0) {
      costInfo =
          '€${price.toStringAsFixed(2)} · ~€${(price / total * 18).toStringAsFixed(2)} / shot';
    }
    final origin = (r['origin'] as String?)?.trim() ?? '';
    final region = (r['region'] as String?)?.trim() ?? '';
    final notes = (r['notes'] as String?)?.trim() ?? '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 4, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _editRating(r),
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: AppTheme.ratingColor(rating),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(rating?.toStringAsFixed(1) ?? '?',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 16)),
                      const Icon(Icons.edit, color: Colors.white70, size: 11),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r['brand']?.toString() ?? '',
                        style: TextStyle(
                            fontSize: 12.5,
                            color: cs.primary,
                            fontWeight: FontWeight.w600)),
                    Text(r['blend']?.toString() ?? '',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                    if (origin.isNotEmpty || region.isNotEmpty)
                      Row(children: [
                        Icon(
                            r['origin_lat'] != null
                                ? Icons.location_on
                                : Icons.location_off_outlined,
                            size: 14,
                            color: cs.onSurfaceVariant),
                        const SizedBox(width: 2),
                        Expanded(
                          child: Text(
                            [origin, region]
                                .where((e) => e.isNotEmpty)
                                .join(' · '),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13, color: cs.onSurfaceVariant),
                          ),
                        ),
                      ]),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') _editNotes(r);
                  if (v == 'finish') _setFinished(r, true);
                  if (v == 'restore') _setFinished(r, false);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                      value: 'edit', child: Text('Edit details')),
                  if (r['archived'] == 1)
                    const PopupMenuItem(
                        value: 'restore', child: Text('Put back on shelf'))
                  else
                    const PopupMenuItem(
                        value: 'finish', child: Text('Finish bag')),
                ],
              ),
            ]),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: frac,
                      minHeight: 8,
                      backgroundColor: cs.surfaceContainerHighest,
                      color: frac < .15 ? cs.error : cs.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${remaining.toStringAsFixed(0)} g left of ${total.toStringAsFixed(0)} g'
                    '${remaining > 0 ? ' · ~${(remaining / 18).floor()} shots' : ' · finished'}',
                    style:
                        TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
                  if (flavors.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final f in flavors)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: cs.secondaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(f, style: const TextStyle(fontSize: 12)),
                        ),
                    ]),
                  ],
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(notes, style: const TextStyle(fontSize: 13)),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    [if (costInfo != null) costInfo, 'Added $dateStr']
                        .join(' · '),
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          decoration: InputDecoration(labelText: label),
        ),
      );

  Widget _numField(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
        ),
      );
}
