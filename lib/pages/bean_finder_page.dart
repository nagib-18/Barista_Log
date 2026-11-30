import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../mistral_service.dart';

/// Shows AI bean suggestions based on the user's roasts and shots.
class BeanFinderPage extends StatefulWidget {
  const BeanFinderPage({super.key});
  @override
  State<BeanFinderPage> createState() => _BeanFinderPageState();
}

class _BeanFinderPageState extends State<BeanFinderPage> {
  late Future<BeanFinderResult> _future;

  @override
  void initState() {
    super.initState();
    _future = MistralService.findBeans();
  }

  void _retry() => setState(() => _future = MistralService.findBeans());

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text("Couldn't open link")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Find new beans'),
        backgroundColor: Colors.brown,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Search again',
            onPressed: _retry,
          ),
        ],
      ),
      body: FutureBuilder<BeanFinderResult>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.brown),
                    SizedBox(height: 16),
                    Text(
                      'Learning your taste and searching European roasters…\n'
                      'This can take up to a minute.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      snap.error.toString().replaceFirst('Exception: ', ''),
                      style: const TextStyle(color: Colors.red),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: _retry,
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.brown,
                          foregroundColor: Colors.white),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          return _buildResult(snap.data!);
        },
      ),
    );
  }

  Widget _buildResult(BeanFinderResult r) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!r.liveSearch)
          Card(
            color: Colors.amber.shade50,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Colors.brown, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "Web search isn't available on your Mistral plan, so these "
                      "ideas come from the AI's own knowledge — not checked live. "
                      "Use \"Find online\" to see if they're in stock.",
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (r.tasteSummary.isNotEmpty)
          Card(
            color: Colors.brown.shade50,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.favorite, color: Colors.brown, size: 18),
                    SizedBox(width: 6),
                    Text('What you like',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ]),
                  const SizedBox(height: 6),
                  Text(r.tasteSummary),
                ],
              ),
            ),
          ),
        if (r.suggestions.isEmpty)
          // Model didn't return the JSON format: show its answer as-is.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(r.rawText),
            ),
          ),
        ...r.suggestions.map(_suggestionCard),
        if (r.sources.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Sources searched',
              style: TextStyle(fontWeight: FontWeight.bold)),
          ...r.sources.map((s) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.link, size: 18),
                title:
                    Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(Uri.tryParse(s.url)?.host ?? s.url,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => _open(s.url),
              )),
        ],
        const SizedBox(height: 12),
        const Text(
          'Suggestions come from a live web search. Prices and stock can change — '
          'check the shop page before ordering.',
          style: TextStyle(color: Colors.grey, fontSize: 12),
        ),
      ],
    );
  }

  Widget _suggestionCard(BeanSuggestion s) {
    final details =
        [s.origin, s.process, s.roast].where((e) => e.isNotEmpty).join(' · ');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.coffee,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (s.roaster.isNotEmpty)
              Text(s.roaster, style: const TextStyle(color: Colors.brown)),
            if (details.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(details, style: const TextStyle(fontSize: 13)),
            ],
            if (s.flavors.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: -6,
                children: s.flavors
                    .map((f) => Chip(
                          label: Text(f, style: const TextStyle(fontSize: 12)),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
            ],
            if (s.why.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(s.why, style: const TextStyle(fontStyle: FontStyle.italic)),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                if (s.price.isNotEmpty)
                  Expanded(
                    child: Text(s.price,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  )
                else
                  const Spacer(),
                if (s.url.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _open(s.url),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Open shop'),
                  )
                else
                  TextButton.icon(
                    onPressed: () =>
                        _open(Uri.https('www.google.com', '/search', {
                      'q': '${s.roaster} ${s.coffee} coffee beans'.trim(),
                    }).toString()),
                    icon: const Icon(Icons.search, size: 18),
                    label: const Text('Find online'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
