import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../db_helper.dart';
import '../mistral_service.dart';
import '../csv_backup.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _cleaningReminder = true;
  int _shotsSinceReset = 0;
  final _tempCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _shotCountCtrl = TextEditingController();
  final _promptCtrl = TextEditingController();
  final _visionModelCtrl = TextEditingController();
  final _finderModelCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _suggestCountCtrl = TextEditingController();
  final _finderPrefsCtrl = TextEditingController();
  bool _showKey = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tempCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _shotCountCtrl.dispose();
    _promptCtrl.dispose();
    _visionModelCtrl.dispose();
    _finderModelCtrl.dispose();
    _countryCtrl.dispose();
    _budgetCtrl.dispose();
    _suggestCountCtrl.dispose();
    _finderPrefsCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final val = await DatabaseHelper.instance.getSetting('cleaning_reminder');
    final count = await DatabaseHelper.instance.getShotsSinceReset();
    final temp = await DatabaseHelper.instance.getSetting('default_brew_temp');
    final key = await DatabaseHelper.instance.getSetting('mistral_api_key');
    final model = await DatabaseHelper.instance.getSetting('mistral_model');
    final shots = await DatabaseHelper.instance.getSetting('ai_shot_count');
    final prompt =
        await DatabaseHelper.instance.getSetting('mistral_system_prompt');
    final db = DatabaseHelper.instance;
    final visionModel = await db.getSetting(MistralService.kVisionModel);
    final finderModel = await db.getSetting(MistralService.kFinderModel);
    final country = await db.getSetting(MistralService.kShipCountry);
    final budget = await db.getSetting(MistralService.kBudget);
    final suggestCount = await db.getSetting(MistralService.kSuggestionCount);
    final finderPrefs = await db.getSetting(MistralService.kFinderPrefs);
    if (!mounted) return;
    setState(() {
      _cleaningReminder = val != 'false';
      _shotsSinceReset = count;
      _tempCtrl.text = temp ?? '93';
      _apiKeyCtrl.text = key ?? '';
      _modelCtrl.text = model ?? MistralService.defaultModel;
      _shotCountCtrl.text = shots ?? '${MistralService.defaultShotCount}';
      _promptCtrl.text = (prompt == null || prompt.trim().isEmpty)
          ? MistralService.defaultSystemPrompt.trim()
          : prompt;
      _visionModelCtrl.text = visionModel ?? MistralService.defaultVisionModel;
      _finderModelCtrl.text = finderModel ?? MistralService.defaultFinderModel;
      _countryCtrl.text = country ?? '';
      _budgetCtrl.text = budget ?? '';
      _suggestCountCtrl.text =
          suggestCount ?? '${MistralService.defaultSuggestionCount}';
      _finderPrefsCtrl.text = finderPrefs ?? '';
    });
  }

  void _toggle(bool v) async {
    await DatabaseHelper.instance.setSetting('cleaning_reminder', v.toString());
    setState(() => _cleaningReminder = v);
  }

  void _saveBrewTemp() async {
    final v = _tempCtrl.text.trim();
    await DatabaseHelper.instance.setSetting('default_brew_temp', v);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Default brew temp saved!")));
    }
  }

  void _saveAiSettings() async {
    final db = DatabaseHelper.instance;
    final count = int.tryParse(_shotCountCtrl.text.trim());
    await db.setSetting('mistral_api_key', _apiKeyCtrl.text.trim());
    await db.setSetting(
        'mistral_model',
        _modelCtrl.text.trim().isEmpty
            ? MistralService.defaultModel
            : _modelCtrl.text.trim());
    await db.setSetting('ai_shot_count',
        '${(count == null || count < 1) ? MistralService.defaultShotCount : count.clamp(1, 20)}');
    // Store empty when it equals the default, so future default updates apply.
    final prompt = _promptCtrl.text.trim();
    await db.setSetting('mistral_system_prompt',
        prompt == MistralService.defaultSystemPrompt.trim() ? '' : prompt);

    String orDefault(TextEditingController c, String def) =>
        c.text.trim().isEmpty ? def : c.text.trim();
    await db.setSetting(MistralService.kVisionModel,
        orDefault(_visionModelCtrl, MistralService.defaultVisionModel));
    await db.setSetting(MistralService.kFinderModel,
        orDefault(_finderModelCtrl, MistralService.defaultFinderModel));
    await db.setSetting(MistralService.kShipCountry, _countryCtrl.text.trim());
    final budget =
        double.tryParse(_budgetCtrl.text.trim().replaceAll(',', '.'));
    await db.setSetting(MistralService.kBudget,
        budget == null || budget <= 0 ? '' : _budgetCtrl.text.trim());
    final sCount = int.tryParse(_suggestCountCtrl.text.trim());
    await db.setSetting(MistralService.kSuggestionCount,
        '${(sCount == null || sCount < 1) ? MistralService.defaultSuggestionCount : sCount.clamp(1, 10)}');
    await db.setSetting(
        MistralService.kFinderPrefs, _finderPrefsCtrl.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text("AI settings saved!")));
    }
    _load();
  }

  bool _busy = false;

  Future<void> _exportBackup() async {
    setState(() => _busy = true);
    try {
      await CsvBackup.exportAll();
    } catch (e) {
      _show('Export failed', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importCsv() async {
    setState(() => _busy = true);
    try {
      final summary = await CsvBackup.pickAndImport();
      if (summary != null) _show('Import finished', summary);
      _load();
    } catch (e) {
      _show('Import failed', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String title, String msg) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(msg)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  void _confirmResetCounter() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Reset Cleaning Counter"),
        content: const Text(
            "This will reset the shot counter used for cleaning reminders. Your shot history is not deleted."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel")),
          ElevatedButton(
            onPressed: () async {
              await DatabaseHelper.instance.resetCleaningCounter();
              if (mounted) Navigator.pop(context);
              _load();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Cleaning counter reset!")),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.brown),
            child: const Text("Reset", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ── AI section ──────────────────────────────────────────────────────

  Widget _aiCard(IconData icon, String title, String subtitle,
          List<Widget> children) =>
      Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(icon, color: Colors.brown),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ]),
              const SizedBox(height: 4),
              Text(subtitle,
                  style: const TextStyle(color: Colors.grey, fontSize: 13)),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      );

  Widget _aiField(TextEditingController c, String label,
          {TextInputType? keyboard, String? hint, String? suffix}) =>
      TextField(
        controller: c,
        autocorrect: false,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          suffixText: suffix,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      );

  List<Widget> _aiSection() => [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Row(children: [
            Icon(Icons.auto_awesome, color: Colors.brown),
            SizedBox(width: 8),
            Text("AI (Mistral)",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ]),
        ),

        // Account
        _aiCard(
            Icons.key,
            "Mistral API key",
            "Used by all AI features. Stored only on this phone. Get one at console.mistral.ai",
            [
              TextField(
                controller: _apiKeyCtrl,
                obscureText: !_showKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Mistral API key',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: Icon(
                        _showKey ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showKey = !_showKey),
                  ),
                ),
              ),
            ]),
        const SizedBox(height: 8),

        // Shot analysis
        _aiCard(Icons.coffee_maker, "Shot analysis",
            "\"Analyse last shots\" on the Espresso In page.", [
          Row(children: [
            Expanded(flex: 3, child: _aiField(_modelCtrl, 'Model')),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _aiField(_shotCountCtrl, 'Shots to analyse',
                  keyboard: TextInputType.number),
            ),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _promptCtrl,
            minLines: 4,
            maxLines: 12,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'System prompt (instructions for the AI)',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() =>
                  _promptCtrl.text = MistralService.defaultSystemPrompt.trim()),
              icon: const Icon(Icons.restore, size: 18),
              label: const Text("Reset prompt"),
            ),
          ),
        ]),
        const SizedBox(height: 8),

        // Bag scanner
        _aiCard(
            Icons.document_scanner,
            "Bag scanner",
            "\"Scan bag with AI\" on the Roasts page fills the form from a photo. Needs a vision model.",
            [_aiField(_visionModelCtrl, 'Vision model')]),
        const SizedBox(height: 8),

        // Bean finder
        _aiCard(
            Icons.travel_explore,
            "Bean finder",
            "\"Find new beans\" on the Roasts page learns your taste from your espresso log (ratings, taste tags, notes), then suggests beans from European roasters (live web search when your Mistral plan allows it).",
            [
              _aiField(_finderModelCtrl, 'Model'),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: _aiField(_countryCtrl, 'Ships to (country)',
                      hint: 'e.g. Netherlands'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _aiField(_suggestCountCtrl, 'Suggestions',
                      keyboard: TextInputType.number),
                ),
              ]),
              const SizedBox(height: 8),
              _aiField(_budgetCtrl, 'Budget per 250 g (optional)',
                  keyboard:
                      const TextInputType.numberWithOptions(decimal: true),
                  suffix: '€'),
              const SizedBox(height: 8),
              TextField(
                controller: _finderPrefsCtrl,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Extra preferences (optional)',
                  hintText: 'e.g. no decaf, prefer light roasts, organic',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ]),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _saveAiSettings,
            icon: const Icon(Icons.save),
            label: const Text("Save AI settings"),
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.brown, foregroundColor: Colors.white),
          ),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // ── Brew Temperature ──
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.thermostat, color: Colors.brown),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text("Default Brew Temperature",
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ]),
                const SizedBox(height: 4),
                const Text("Pre-filled on every new shot log",
                    style: TextStyle(color: Colors.grey, fontSize: 13)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _tempCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Temperature (°C)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _saveBrewTemp,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.brown,
                        foregroundColor: Colors.white),
                    child: const Text("Save"),
                  ),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // ── Backup & Import ──
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.backup, color: Colors.brown),
                  SizedBox(width: 8),
                  Text("Backup & Import",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 4),
                const Text(
                    "Export saves shots, cafe visits and roasts as CSV files. "
                    "Import accepts those files and older 'Export CSV' files. "
                    "Duplicates are skipped.",
                    style: TextStyle(color: Colors.grey, fontSize: 13)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _exportBackup,
                      icon: const Icon(Icons.upload_file),
                      label: const Text("Export all"),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _busy ? null : _importCsv,
                      icon: const Icon(Icons.download),
                      label: const Text("Import CSV"),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.brown,
                          foregroundColor: Colors.white),
                    ),
                  ),
                ]),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: LinearProgressIndicator(color: Colors.brown),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // ── Cleaning Reminder ──
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: SwitchListTile(
            title: const Text("Cleaning Reminder"),
            subtitle: Text(
                "Alert every 120 shots  (since last reset: $_shotsSinceReset shots)"),
            value: _cleaningReminder,
            onChanged: _toggle,
            activeThumbColor: Colors.brown,
            secondary: const Icon(Icons.cleaning_services),
          ),
        ),
        const SizedBox(height: 8),

        // ── Reset Counter ──
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.restart_alt, color: Colors.brown),
            title: const Text("Reset Cleaning Counter"),
            subtitle:
                const Text("Mark machine as cleaned — resets the shot count"),
            trailing: const Icon(Icons.chevron_right),
            onTap: _confirmResetCounter,
          ),
        ),
        const SizedBox(height: 16),

        ..._aiSection(),
        const SizedBox(height: 16),

        // ── Support ──
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.coffee, color: Colors.brown),
            title: const Text("Support the Developer"),
            subtitle: const Text("Buy me a coffee \u2615"),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => launchUrl(
              Uri.parse('https://buymeacoffee.com/mzcoffee'),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ),
        const SizedBox(height: 32),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("About",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text(
                "Barista Log v4.0\nYour personal coffee tracking companion.",
                style: TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
