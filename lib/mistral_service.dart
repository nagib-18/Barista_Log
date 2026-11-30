import 'dart:convert';
import 'package:http/http.dart' as http;
import 'db_helper.dart';

/// Sends recent espresso shots to Mistral and returns dial-in advice.
class MistralService {
  static const _endpoint = 'https://api.mistral.ai/v1/chat/completions';
  static const defaultModel = 'mistral-small-latest';
  static const defaultShotCount = 5;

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
    final db = DatabaseHelper.instance;
    final apiKey = (await db.getSetting('mistral_api_key'))?.trim() ?? '';
    if (apiKey.isEmpty) {
      throw Exception('No Mistral API key set. Add it in Settings.');
    }
    final model = (await db.getSetting('mistral_model'))?.trim();
    final customPrompt = (await db.getSetting('mistral_system_prompt'))?.trim();
    final systemPrompt = (customPrompt == null || customPrompt.isEmpty)
        ? defaultSystemPrompt
        : customPrompt;
    final count = int.tryParse(await db.getSetting('ai_shot_count') ?? '') ??
        defaultShotCount;

    final shots = await db.getRecentHomeShots(count, roastId: roastId);
    if (shots.isEmpty) {
      throw Exception('No shots logged yet to analyse.');
    }

    final res = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({
            'model': (model == null || model.isEmpty) ? defaultModel : model,
            'temperature': 0.3,
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              {
                'role': 'user',
                'content':
                    'Here are my last ${shots.length} shots, newest first:\n\n'
                        '${_formatShots(shots)}\nWhat should I change?',
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 60));

    if (res.statusCode == 401) {
      throw Exception(
          'Mistral rejected the API key (401). Check it in Settings.');
    }
    if (res.statusCode == 429) {
      throw Exception(
          'Mistral rate limit / quota reached (429). Try again later.');
    }
    if (res.statusCode != 200) {
      throw Exception('Mistral error ${res.statusCode}: ${res.body}');
    }

    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final content = data['choices']?[0]?['message']?['content'];
    if (content is! String || content.trim().isEmpty) {
      throw Exception('Mistral returned an empty answer.');
    }
    return content.trim();
  }
}
