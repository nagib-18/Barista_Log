import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'db_helper.dart';

/// What the bag scanner could read from a photo. Null = not visible.
class BagScanResult {
  final String? brand, blend, origin, region, notes;
  final List<String> flavors;
  final double? weightG, priceEur;
  const BagScanResult({
    this.brand,
    this.blend,
    this.origin,
    this.region,
    this.notes,
    this.flavors = const [],
    this.weightG,
    this.priceEur,
  });
}

class BeanSuggestion {
  final String roaster, coffee, origin, process, roast, price, url, why;
  final List<String> flavors;
  const BeanSuggestion({
    required this.roaster,
    required this.coffee,
    required this.origin,
    required this.process,
    required this.roast,
    required this.price,
    required this.url,
    required this.why,
    required this.flavors,
  });
}

class BeanFinderResult {
  final String tasteSummary;
  final List<BeanSuggestion> suggestions;

  /// Raw answer, shown when the model didn't return parsable JSON.
  final String rawText;

  /// Web pages the search actually used (title, url).
  final List<({String title, String url})> sources;

  /// False when web search wasn't available and the model answered from
  /// its own knowledge (no live prices/stock, no product links).
  final bool liveSearch;
  const BeanFinderResult({
    required this.tasteSummary,
    required this.suggestions,
    required this.rawText,
    required this.sources,
    required this.liveSearch,
  });
}

/// All Mistral AI features: shot analysis, bag scanner, bean finder.
class MistralService {
  static const _base = 'https://api.mistral.ai/v1';
  static const defaultModel = 'mistral-small-latest';
  static const defaultVisionModel = 'mistral-medium-latest';
  static const defaultFinderModel = 'mistral-medium-latest';
  static const defaultShotCount = 5;
  static const defaultSuggestionCount = 5;

  // Settings keys (stored in the app's settings table).
  static const kApiKey = 'mistral_api_key';
  static const kModel = 'mistral_model';
  static const kShotCount = 'ai_shot_count';
  static const kSystemPrompt = 'mistral_system_prompt';
  static const kVisionModel = 'mistral_vision_model';
  static const kFinderModel = 'bean_finder_model';
  static const kShipCountry = 'bean_ship_country';
  static const kBudget = 'bean_budget_250g';
  static const kSuggestionCount = 'bean_suggestion_count';
  static const kFinderPrefs = 'bean_finder_prefs';

  /// Used when the user hasn't set their own prompt in Settings.
  static const defaultSystemPrompt = '''
You are an experienced specialty-coffee barista helping a home user dial in espresso.
You get their most recent shots (newest first) with dose, yield, ratio, time, grind,
temperature, taste outcome, rating and their own notes.

Respond in this structure, short and concrete:
1. What the data shows (trends across the shots, what changed between them).
2. The single most likely problem right now.
3. Exactly what to change on the NEXT shot (one or two variables, with numbers,
   e.g. "grind 1 step finer", "dose 18.0 g -> 18.5 g", "aim for 36 g in 28-30 s").
4. Optional: one secondary tip.

Change one main variable at a time. Grind settings are machine-specific numbers;
only talk about "finer"/"coarser" relative to what the user used.
If data is missing (no time or yield), say what to record next time.
Keep it under 200 words.''';

  static const _bagScanPrompt = '''
You read photos of specialty coffee bags and extract what is printed on them.
Return ONLY a JSON object with exactly these keys:
{
  "brand": roaster / brand name,
  "blend": coffee or product name (e.g. "Ethiopia Guji" or "House Espresso"),
  "origin": place for a map pin, formatted "Region, Country" or just "Country"
            (e.g. "Yirgacheffe, Ethiopia"); for multi-origin blends use the first origin country,
  "region": growing region, farm, washing station or producer if printed,
  "flavor_notes": array of short tasting notes printed on the bag (e.g. ["jasmine","peach"]),
  "weight_g": net weight in grams as a number (convert kg/oz),
  "price_eur": price in euros as a number, only if printed,
  "process": e.g. "washed", "natural", "honey",
  "roast_level": e.g. "light", "medium", "espresso roast",
  "variety": coffee variety if printed,
  "altitude": altitude if printed, e.g. "1900-2100 masl"
}
Use null (or [] for flavor_notes) for anything not clearly visible. Never guess.

Spelling matters most. Copy names letter by letter exactly as printed, keeping accents
and capitalisation. Brand names are often stylised logos that are hard to read: cross-check
the logo against other printed text (website / URL, e-mail, address, small print on the back)
and use the spelling found there. If transcribed text from an OCR pass is provided, trust its
spelling over your own reading of the image. If the brand matches one of the user's known
brands (allowing for logo styling), use the known spelling exactly.''';

  static const _finderInstructions = '''
You are a specialty-coffee buyer helping a home espresso drinker find their next beans.
Use web search to find coffees that are CURRENTLY for sale from roasters' online shops
in Europe. Only suggest products you actually found on a shop page during this search,
and give that exact product page URL. Never invent roasters, products, prices or links.
Prefer roasters that ship to the user's country. Prefer whole-bean coffee suitable for espresso
(or omni roasts). Do not suggest coffees the user has already bought.''';

  // ── Shared helpers ──────────────────────────────────────────────────

  static Future<String> _setting(String key, String fallback) async {
    final v = (await DatabaseHelper.instance.getSetting(key))?.trim();
    return (v == null || v.isEmpty) ? fallback : v;
  }

  static Future<String> _apiKey() async {
    final key = await _setting(kApiKey, '');
    if (key.isEmpty) {
      throw Exception('No Mistral API key set. Add it in Settings → AI.');
    }
    return key;
  }

  static Future<Map<String, dynamic>> _post(
      String path, String apiKey, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 60)}) async {
    final res = await http
        .post(
          Uri.parse('$_base$path'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);

    if (res.statusCode == 401) {
      throw Exception(
          'Mistral rejected the API key (401). Check it in Settings.');
    }
    if (res.statusCode == 429) {
      throw Exception(
          'Mistral rate limit / quota reached (429). Try again later.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw MistralHttpException(res.statusCode, utf8.decode(res.bodyBytes));
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  static String _chatContent(Map<String, dynamic> data) {
    final content = data['choices']?[0]?['message']?['content'];
    if (content is! String || content.trim().isEmpty) {
      throw Exception('Mistral returned an empty answer.');
    }
    return content.trim();
  }

  /// Pulls a JSON value out of model text (handles ```json fences / chatter).
  static dynamic _extractJson(String text, {required bool array}) {
    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(text);
    final candidates = <String>[
      if (fence != null) fence.group(1)!,
      text,
    ];
    final open = array ? '[' : '{', close = array ? ']' : '}';
    for (final c in candidates) {
      final s = c.indexOf(open), e = c.lastIndexOf(close);
      if (s == -1 || e <= s) continue;
      try {
        return jsonDecode(c.substring(s, e + 1));
      } catch (_) {}
    }
    return null;
  }

  static String? _str(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return (s.isEmpty || s.toLowerCase() == 'null') ? null : s;
  }

  static double? _num(dynamic v) {
    if (v is num) return v.toDouble();
    final s = _str(v);
    if (s == null) return null;
    final m = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(s);
    return m == null ? null : double.tryParse(m.group(0)!.replaceAll(',', '.'));
  }

  static List<String> _strList(dynamic v) {
    if (v is List) return v.map(_str).whereType<String>().toList();
    final s = _str(v);
    return s == null
        ? []
        : s.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  // ── 1. Shot analysis ────────────────────────────────────────────────

  /// Builds a compact text table of the shots for the prompt.
  static String _formatShots(List<Map<String, dynamic>> shots) {
    final b = StringBuffer();
    for (var i = 0; i < shots.length; i++) {
      final s = shots[i];
      String n(dynamic v, [int d = 1]) =>
          v == null ? '?' : (v as num).toStringAsFixed(d);
      String t(dynamic v) => (v == null || v.toString().trim().isEmpty)
          ? '-'
          : v.toString().trim();

      b.writeln('Shot ${i + 1} (${t(s['date'])}):');
      b.writeln(
          '  type: ${t(s['shot'])} | coffee: ${t(s['brand'])} ${t(s['blend'])}');
      b.writeln(
          '  dose: ${n(s['weight_in'])} g | yield: ${n(s['weight_out'])} g'
          ' | ratio: 1:${n(s['ratio'])} | time: ${s['shot_time'] ?? '?'} s');
      b.writeln(
          '  grind: ${t(s['grind_setting'])} | temp: ${n(s['brew_temp'])} C');
      b.writeln('  taste: ${t(s['taste_tag'])} | rating: ${n(s['rating'])}/5'
          ' | notes: ${t(s['review'])}');
    }
    return b.toString();
  }

  /// Analyses the last [count] shots (optionally only of one roast).
  /// Throws a readable [Exception] on any failure.
  static Future<String> analyzeRecentShots({int? roastId}) async {
    final apiKey = await _apiKey();
    final model = await _setting(kModel, defaultModel);
    final systemPrompt = await _setting(kSystemPrompt, defaultSystemPrompt);
    final count =
        int.tryParse(await _setting(kShotCount, '')) ?? defaultShotCount;

    final shots = await DatabaseHelper.instance
        .getRecentHomeShots(count, roastId: roastId);
    if (shots.isEmpty) {
      throw Exception('No shots logged yet to analyse.');
    }

    final data = await _post('/chat/completions', apiKey, {
      'model': model,
      'temperature': 0.3,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {
          'role': 'user',
          'content': 'Here are my last ${shots.length} shots, newest first:\n\n'
              '${_formatShots(shots)}\nWhat should I change?',
        },
      ],
    });
    return _chatContent(data);
  }

  // ── 2. Bag scanner ──────────────────────────────────────────────────

  /// Transcribes the text in an image with Mistral OCR. Returns null on any
  /// failure (e.g. OCR not available on the account) so scanning still works.
  static Future<String?> _ocr(String apiKey, String dataUri) async {
    try {
      final data = await _post(
        '/ocr',
        apiKey,
        {
          'model': 'mistral-ocr-latest',
          'document': {'type': 'image_url', 'image_url': dataUri},
        },
        timeout: const Duration(seconds: 60),
      );
      final text = (data['pages'] as List? ?? const [])
          .whereType<Map>()
          .map((p) => (p['markdown'] ?? '').toString())
          .join('\n')
          .trim();
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }

  /// Reads a coffee-bag photo and returns the fields it could see.
  static Future<BagScanResult> scanCoffeeBag(Uint8List imageBytes,
      {String mimeType = 'image/jpeg'}) async {
    final apiKey = await _apiKey();
    final model = await _setting(kVisionModel, defaultVisionModel);
    final dataUri = 'data:$mimeType;base64,${base64Encode(imageBytes)}';

    // Step 1 (best effort): exact text transcription with Mistral OCR.
    final ocrText = await _ocr(apiKey, dataUri);

    // Brands the user already logged, so known roasters get their spelling.
    final brands = await DatabaseHelper.instance.getKnownBrands();

    final userText = StringBuffer('Extract the details of this coffee bag.');
    if (brands.isNotEmpty) {
      userText.write('\n\nMy known brands: ${brands.join(', ')}');
    }
    if (ocrText != null) {
      userText.write('\n\nOCR transcription of the photo (exact spelling):\n'
          '"""\n${_clip(ocrText, 4000)}\n"""');
    }

    // Step 2: read the fields from the photo + OCR text.
    final data = await _post(
      '/chat/completions',
      apiKey,
      {
        'model': model,
        'temperature': 0.0,
        'response_format': {'type': 'json_object'},
        'messages': [
          {'role': 'system', 'content': _bagScanPrompt},
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': userText.toString()},
              {'type': 'image_url', 'image_url': dataUri},
            ],
          },
        ],
      },
      timeout: const Duration(seconds: 90),
    );

    final json = _extractJson(_chatContent(data), array: false);
    if (json is! Map) {
      throw Exception('Could not read the bag. Try a sharper, closer photo.');
    }
    final notes = [
      _str(json['process']),
      _str(json['roast_level']),
      _str(json['variety']),
      _str(json['altitude']),
    ].whereType<String>().join(' · ');

    final result = BagScanResult(
      brand: _str(json['brand']),
      blend: _str(json['blend']),
      origin: _str(json['origin']),
      region: _str(json['region']),
      notes: notes.isEmpty ? null : notes,
      flavors: _strList(json['flavor_notes']),
      weightG: _num(json['weight_g']),
      priceEur: _num(json['price_eur']),
    );
    if (result.brand == null &&
        result.blend == null &&
        result.origin == null &&
        result.flavors.isEmpty) {
      throw Exception(
          'No coffee details found in the photo. Try the front label, closer.');
    }
    return result;
  }

  // ── 3. Bean finder ──────────────────────────────────────────────────

  static String _beanKey(dynamic brand, dynamic blend) =>
      '${(brand ?? '').toString().trim().toLowerCase()}|'
      '${(blend ?? '').toString().trim().toLowerCase()}';

  /// Summarises the user's taste from the espresso log: one entry per distinct
  /// bean (brand + blend) with its shot stats, taste tags and written reviews.
  /// If shots were linked to a roast, its origin / flavours / price are added.
  static Future<String> buildTasteProfile() async {
    final db = DatabaseHelper.instance;
    final beans = await db.getEspressoBeans();
    if (beans.isEmpty) {
      throw Exception('Log some espresso shots (with brand or blend) first, '
          'so there is something to learn your taste from.');
    }
    final shots = await db.getHomeLogs(); // newest first
    final roastsById = {
      for (final r in await db.getRoasts())
        if (r['id'] is int) r['id'] as int: r
    };

    final shotsOf = <String, List<Map<String, dynamic>>>{};
    for (final s in shots) {
      shotsOf.putIfAbsent(_beanKey(s['brand'], s['blend']), () => []).add(s);
    }

    String? n(dynamic v, [int d = 1]) => v is num ? v.toStringAsFixed(d) : null;

    final b = StringBuffer();
    for (final bean in beans.take(40)) {
      final count = (bean['shots'] as num?)?.toInt() ?? 0;
      b.writeln(
          '- ${_str(bean['brand']) ?? '?'} – ${_str(bean['blend']) ?? '?'}'
          ' ($count shot${count == 1 ? '' : 's'})');

      final ratings = [
        if (n(bean['avg_rating']) != null) 'avg ${n(bean['avg_rating'])}/5',
        if (n(bean['best_rating']) != null) 'best ${n(bean['best_rating'])}',
        if (n(bean['worst_rating']) != null) 'worst ${n(bean['worst_rating'])}',
      ];
      if (ratings.isNotEmpty) b.writeln('  rating: ${ratings.join(', ')}');

      final recipe = [
        if (n(bean['avg_dose']) != null) 'dose ${n(bean['avg_dose'])} g',
        if (n(bean['avg_yield']) != null) 'yield ${n(bean['avg_yield'])} g',
        if (n(bean['avg_ratio']) != null) 'ratio 1:${n(bean['avg_ratio'])}',
        if (n(bean['avg_time'], 0) != null) 'time ${n(bean['avg_time'], 0)} s',
        if (n(bean['avg_temp']) != null) 'temp ${n(bean['avg_temp'])} C',
      ];
      if (recipe.isNotEmpty) b.writeln('  avg recipe: ${recipe.join(', ')}');
      final drinks = _str(bean['drinks']);
      if (drinks != null) b.writeln('  drinks: $drinks');

      final rs = shotsOf[_beanKey(bean['brand'], bean['blend'])] ?? const [];
      final tags = <String, int>{};
      for (final s in rs) {
        final t = _str(s['taste_tag']);
        if (t != null) tags[t] = (tags[t] ?? 0) + 1;
      }
      if (tags.isNotEmpty) {
        b.writeln('  taste: '
            '${tags.entries.map((e) => '${e.key} ×${e.value}').join(', ')}');
      }

      // My written opinions, most recent first, without repeats.
      final seen = <String>{};
      final opinions = <String>[];
      for (final s in rs) {
        final o = _str(s['review']);
        if (o != null && seen.add(o.toLowerCase())) {
          opinions.add('${n(s['rating']) ?? '?'}/5: ${_clip(o, 140)}');
        }
        if (opinions.length == 8) break;
      }
      if (opinions.isNotEmpty) {
        b.writeln('  my notes: "${opinions.join('" ; "')}"');
      }

      // Extra bean info, only when shots were linked to a roast.
      final ids = (_str(bean['roast_ids']) ?? '')
          .split(',')
          .map((e) => int.tryParse(e.trim()))
          .whereType<int>();
      final linked = ids.map((id) => roastsById[id]).whereType<Map>().toList();
      if (linked.isNotEmpty) {
        final r = linked.first;
        final extra = <String>[
          if (_str(r['origin']) != null) 'origin: ${_str(r['origin'])}',
          if (_str(r['region']) != null) 'region: ${_str(r['region'])}',
        ];
        final flavors = {
          for (final x in linked)
            for (final f in _strList(x['flavor_profile'])) f.toLowerCase(): f
        }.values;
        if (flavors.isNotEmpty) extra.add('flavors: ${flavors.join(', ')}');
        final price = (r['price'] as num?)?.toDouble();
        final weight = (r['total_weight'] as num?)?.toDouble();
        if (price != null && price > 0 && weight != null && weight > 0) {
          extra.add('paid €${(price / weight * 250).toStringAsFixed(2)}/250 g');
        }
        if (extra.isNotEmpty) b.writeln('  bean: ${extra.join(' | ')}');
      }
    }
    return b.toString();
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  /// Learns the user's taste from the espresso log and suggests beans sold
  /// in Europe. Uses Mistral web search when the account allows it; otherwise
  /// falls back to the model's own knowledge (marked `liveSearch: false`).
  static Future<BeanFinderResult> findBeans() async {
    final apiKey = await _apiKey();
    final model = await _setting(kFinderModel, defaultFinderModel);
    final country = await _setting(kShipCountry, '');
    final budget = await _setting(kBudget, '');
    final prefs = await _setting(kFinderPrefs, '');
    final count = (int.tryParse(await _setting(kSuggestionCount, '')) ??
            defaultSuggestionCount)
        .clamp(1, 10);
    final profile = await buildTasteProfile();

    final context = StringBuffer()
      ..writeln('This is my espresso log summarised per coffee bean '
          '(best rated first), with my ratings, taste results and notes:')
      ..writeln(profile)
      ..writeln(country.isEmpty
          ? 'Find beans from European roasters that ship within Europe.'
          : 'I live in $country. Find beans from European roasters that ship to $country.')
      ..writeln(budget.isEmpty
          ? 'No fixed budget, but stay close to what I usually pay.'
          : 'Budget: about €$budget per 250 g.');
    if (prefs.isNotEmpty) context.writeln('Extra preferences: $prefs');

    String task(bool live) => '''

First work out what I like (origins, processes, flavour notes, roast style) and dislike
from my ratings, taste tags and my own shot notes. Then ${live ? 'search the web and pick $count coffees currently for sale' : 'suggest $count coffees from well-known European specialty roasters that match'}.

Reply with ONLY one JSON object${live ? ' inside a ```json code block' : ''}, no other text:
{
  "taste_summary": "2-3 sentences on what I like and dislike",
  "suggestions": [
    {
      "roaster": "...", "coffee": "...", "origin": "Region, Country",
      "process": "...", "roast": "light/medium/omni/espresso",
      "flavor_notes": ["...", "..."],
      "price": "${live ? 'e.g. €16.50 / 250 g (as listed)' : 'typical price if you know it, else empty'}",
      "url": "${live ? 'exact product page URL you found' : ''}",
      "why": "one sentence: why it matches my taste"
    }
  ]
}''';

    // 1) Live web search: conversation started directly with a model + tool.
    //    No agent is created (some accounts aren't allowed to create agents).
    try {
      final data = await _post(
        '/conversations',
        apiKey,
        {
          'model': model,
          'instructions': _finderInstructions,
          'tools': [
            {'type': 'web_search'}
          ],
          'completion_args': {'temperature': 0.3},
          'inputs': '$context${task(true)}',
          'stream': false,
          'store': false,
        },
        timeout: const Duration(seconds: 180),
      );
      return _parseFinder(data);
    } on MistralHttpException catch (e) {
      // Not allowed / not supported on this account → use the fallback.
      if (e.status != 400 &&
          e.status != 403 &&
          e.status != 404 &&
          e.status != 422) {
        rethrow;
      }
    }

    // 2) Fallback: plain chat completion from the model's own knowledge.
    final data = await _post(
      '/chat/completions',
      apiKey,
      {
        'model': model,
        'temperature': 0.4,
        'response_format': {'type': 'json_object'},
        'messages': [
          {'role': 'system', 'content': _offlineFinderInstructions},
          {'role': 'user', 'content': '$context${task(false)}'},
        ],
      },
      timeout: const Duration(seconds: 120),
    );
    return _parseSuggestions(_chatContent(data), const [], live: false);
  }

  static const _offlineFinderInstructions = '''
You are a specialty-coffee buyer helping a home espresso drinker find their next beans.
You have NO internet access. Suggest coffees from real, well-known European specialty
roasters that you are confident exist and that regularly sell this kind of coffee.
Never invent roasters, product pages or URLs; leave "url" empty. Offerings are seasonal,
so describe the coffee type (origin, process, profile) the user should look for there.
Do not suggest coffees the user has already had.''';

  /// Reads a /v1/conversations response: assistant text + web sources.
  static BeanFinderResult _parseFinder(Map<String, dynamic> data) {
    final text = StringBuffer();
    final sources = <({String title, String url})>[];
    final seen = <String>{};
    for (final o in (data['outputs'] as List? ?? const [])) {
      if (o is! Map || o['type'] != 'message.output') continue;
      final content = o['content'];
      if (content is String) {
        text.write(content);
      } else if (content is List) {
        for (final c in content) {
          if (c is! Map) continue;
          if (c['type'] == 'text') text.write(c['text'] ?? '');
          if (c['type'] == 'tool_reference') {
            final url = _str(c['url']);
            if (url != null && seen.add(url)) {
              sources.add((title: _str(c['title']) ?? url, url: url));
            }
          }
        }
      }
    }
    return _parseSuggestions(text.toString(), sources, live: true);
  }

  static BeanFinderResult _parseSuggestions(
      String text, List<({String title, String url})> sources,
      {required bool live}) {
    final raw = text.trim();
    if (raw.isEmpty) throw Exception('Mistral returned an empty answer.');

    final json = _extractJson(raw, array: false);
    final suggestions = <BeanSuggestion>[];
    var summary = '';
    if (json is Map) {
      summary = _str(json['taste_summary']) ?? '';
      for (final s in (json['suggestions'] as List? ?? const [])) {
        if (s is! Map) continue;
        final coffee = _str(s['coffee']), roaster = _str(s['roaster']);
        if (coffee == null && roaster == null) continue;
        suggestions.add(BeanSuggestion(
          roaster: roaster ?? '',
          coffee: coffee ?? '',
          origin: _str(s['origin']) ?? '',
          process: _str(s['process']) ?? '',
          roast: _str(s['roast']) ?? '',
          price: _str(s['price']) ?? '',
          // Answers without web search can't be trusted to have real links.
          url: live ? (_str(s['url']) ?? '') : '',
          why: _str(s['why']) ?? '',
          flavors: _strList(s['flavor_notes']),
        ));
      }
    }
    return BeanFinderResult(
      tasteSummary: summary,
      suggestions: suggestions,
      rawText: raw,
      sources: sources,
      liveSearch: live,
    );
  }
}

class MistralHttpException implements Exception {
  final int status;
  final String body;
  MistralHttpException(this.status, this.body);

  /// Mistral's own error text, e.g. {"detail": "..."} or {"message": "..."}.
  String get message {
    try {
      final j = jsonDecode(body);
      if (j is Map) {
        final m = j['message'] ?? j['detail'] ?? j['error'];
        if (m != null) return m is String ? m : jsonEncode(m);
      }
    } catch (_) {}
    return body;
  }

  @override
  String toString() => status == 403
      ? "Mistral says this isn't allowed for your account (403): $message"
      : 'Mistral error $status: $message';
}
