import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../db_helper.dart';
import '../mistral_service.dart';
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
  bool _scanning = false;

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
    final data = await DatabaseHelper.instance.getRoasts();
    if (!mounted) return;
    setState(() => roasts = data);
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

  void _deleteRoast(int id) async {
    await DatabaseHelper.instance.deleteRoast(id);
    _refresh();
    _snack("Roast deleted!");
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _scanning ? null : _scanBag,
              icon: _scanning
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.brown),
                    )
                  : const Icon(Icons.document_scanner, color: Colors.brown),
              label: Text(
                _scanning ? 'Reading the bag…' : 'Scan bag with AI',
                style: const TextStyle(color: Colors.brown),
              ),
            ),
          ),
        ),
        Row(children: [
          Expanded(child: _field(brandCtrl, 'Brand')),
          const SizedBox(width: 10),
          Expanded(child: _field(blendCtrl, 'Blend')),
        ]),
        Row(children: [
          Expanded(child: _field(regionCtrl, 'Region')),
          const SizedBox(width: 10),
          Expanded(child: _numField(weightCtrl, 'Weight (g)')),
        ]),
        Row(children: [
          Expanded(child: _numField(priceCtrl, 'Price Paid (€)')),
          const SizedBox(width: 10),
          Expanded(child: _field(originCtrl, 'Origin (City, Country)')),
        ]),
        _field(notesCtrl, 'Notes'),

        // Flavor profile input
        Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: TextField(
                controller: flavorInputCtrl,
                decoration: const InputDecoration(
                    labelText: 'Add Flavor Note',
                    border: OutlineInputBorder(),
                    isDense: true),
                onSubmitted: (_) => _addFlavor(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            icon: const Icon(Icons.add, color: Colors.brown),
            onPressed: _addFlavor,
          ),
        ]),
        if (_flavorTags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              children: _flavorTags
                  .map((f) => Chip(
                        label: Text(f),
                        onDeleted: () => setState(() => _flavorTags.remove(f)),
                      ))
                  .toList(),
            ),
          ),

        Row(children: [
          const Text("Rating: "),
          Expanded(
            child: Slider(
              value: _rating,
              min: 1,
              max: 5,
              divisions: 8,
              label: _rating.toStringAsFixed(1),
              onChanged: (v) => setState(() => _rating = v),
              activeColor: Colors.brown,
            ),
          ),
          Text(_rating.toStringAsFixed(1)),
        ]),

        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _addRoast,
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.brown, foregroundColor: Colors.white),
            child: const Text("Add Roast"),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const BeanFinderPage()),
              ),
              icon: const Icon(Icons.travel_explore, color: Colors.brown),
              label: const Text('Find new beans',
                  style: TextStyle(color: Colors.brown)),
            ),
            TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MapPage()),
              ),
              icon: const Icon(Icons.map_outlined, color: Colors.brown),
              label: const Text('View Origins Map',
                  style: TextStyle(color: Colors.brown)),
            ),
          ],
        ),
        const Divider(thickness: 2),
        if (roasts.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 32),
            child: Center(
              child: Text("No roasts yet.\nAdd your first bag of coffee above!",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey)),
            ),
          ),
        ...roasts.map(_buildRoastTile),
      ],
    );
  }

  Widget _buildRoastTile(Map<String, dynamic> r) {
    final date = DateTime.tryParse(r['date'] ?? '');
    final dateStr = date != null ? DateFormat('MM/dd/yyyy').format(date) : '';
    final remaining =
        (r['remaining_weight'] as num?)?.toStringAsFixed(1) ?? '0';
    final total = (r['total_weight'] as num?)?.toStringAsFixed(1) ?? '0';
    final rating = (r['rating'] as num?)?.toStringAsFixed(1) ?? '?';
    final pct = (r['total_weight'] != null && (r['total_weight'] as num) > 0)
        ? ((r['remaining_weight'] as num? ?? 0) /
                (r['total_weight'] as num) *
                100)
            .toStringAsFixed(0)
        : '?';

    final flavors = ((r['flavor_profile'] as String?) ?? '')
        .split(',')
        .where((s) => s.isNotEmpty)
        .toList();

    // Cost per gram → estimated cost per shot (assuming ~18g dose)
    String? costInfo;
    final price = (r['price'] as num?)?.toDouble();
    final totalW = (r['total_weight'] as num?)?.toDouble();
    if (price != null && price > 0 && totalW != null && totalW > 0) {
      final costPerGram = price / totalW;
      final costPerShot = costPerGram * 18;
      costInfo =
          '€${price.toStringAsFixed(2)} total  ·  ~€${costPerShot.toStringAsFixed(2)} / shot';
    }

    final subtitleParts = <String>[];
    subtitleParts.add('${remaining}g / ${total}g  ($pct% left)');
    if (costInfo != null) subtitleParts.add(costInfo);
    if ((r['origin'] as String?)?.isNotEmpty == true) {
      final pinned = r['origin_lat'] != null ? '📍' : '';
      subtitleParts.add('$pinned${r['origin']}');
    }
    if ((r['region'] as String?)?.isNotEmpty == true) {
      subtitleParts.add('Region: ${r['region']}');
    }
    if (flavors.isNotEmpty) {
      subtitleParts.add('Flavors: ${flavors.join(', ')}');
    }
    if ((r['notes'] as String?)?.isNotEmpty == true) {
      subtitleParts.add(r['notes'] as String);
    }
    subtitleParts.add(dateStr);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: GestureDetector(
          onTap: () => _editRating(r),
          child: CircleAvatar(
            backgroundColor: Colors.brown,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(rating,
                    style: const TextStyle(color: Colors.white, fontSize: 11)),
                const Icon(Icons.edit, color: Colors.white70, size: 10),
              ],
            ),
          ),
        ),
        title: Text('${r['brand'] ?? ''} – ${r['blend'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitleParts.join('\n')),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_note, color: Colors.brown),
              tooltip: 'Edit notes',
              onPressed: () => _editNotes(r),
            ),
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.red),
              onPressed: () => _deleteRoast(r['id']),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _numField(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
        ),
      );
}
