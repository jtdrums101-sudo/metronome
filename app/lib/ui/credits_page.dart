import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Where each group of sounds comes from and under which licence (the CREDITS.txt files shipped
/// with the sounds). The drum kit's licence, Creative Commons Attribution 4.0, requires this credit.
class CreditsPage extends StatelessWidget {
  const CreditsPage({super.key, this.bundle});
  final AssetBundle? bundle;

  static const sources = [
    ('Drum kit', 'assets/drums/CREDITS.txt'),
    ('Click sounds', 'assets/sounds/CREDITS.txt'),
    ('Spoken counts', 'assets/voice/CREDITS.txt'),
    ('Spoken section names', 'assets/cues/CREDITS.txt'),
  ];

  Future<List<(String, String)>> _load() async {
    final b = bundle ?? rootBundle;
    final out = <(String, String)>[];
    for (final (title, path) in sources) {
      try {
        out.add((title, (await b.loadString(path)).trim()));
      } catch (_) {} // a missing file just leaves that block out
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Licences and credits')),
      body: FutureBuilder<List<(String, String)>>(
        future: _load(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return ListView(
            key: const Key('credits-list'),
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
            children: [
              for (final (title, text) in snap.data!) ...[
                Text(title, style: t.textTheme.titleMedium),
                const SizedBox(height: 4),
                SelectableText(text, style: t.textTheme.bodyMedium),
                const SizedBox(height: 20),
              ],
            ],
          );
        },
      ),
    );
  }
}
