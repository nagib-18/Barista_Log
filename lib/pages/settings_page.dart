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
                  Text("Default Brew Temperature",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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

        // ── AI Shot Analysis (Mistral) ──
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.auto_awesome, color: Colors.brown),
                  SizedBox(width: 8),
                  Text("AI Shot Analysis (Mistral)",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 4),
                const Text(
                    "Key is stored only on this phone. Get one at console.mistral.ai",
                    style: TextStyle(color: Colors.grey, fontSize: 13)),
                const SizedBox(height: 10),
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
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _modelCtrl,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Model',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _shotCountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Shots to analyse',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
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
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: () => setState(() => _promptCtrl.text =
                          MistralService.defaultSystemPrompt.trim()),
                      icon: const Icon(Icons.restore, size: 18),
                      label: const Text("Reset prompt"),
                    ),
                    ElevatedButton(
                      onPressed: _saveAiSettings,
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.brown,
                          foregroundColor: Colors.white),
                      child: const Text("Save"),
                    ),
                  ],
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
