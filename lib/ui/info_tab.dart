import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../build_info.dart';

const String _repo = 'https://github.com/dnafinder/somatwin';

/// Scheda con i dati dell'app: compilazione, autore, avvertenze.
class InfoTab extends StatelessWidget {
  const InfoTab({super.key});

  static String _piattaforma() {
    if (kIsWeb) return 'Web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      _ => defaultTargetPlatform.name,
    };
  }

  Widget _riga(TextTheme tt, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(k, style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
          Expanded(child: SelectableText(v, style: tt.bodyMedium)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final data = dataCompilazione(kBuildData);
    final commit = commitBreve(kBuildCommit);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Somatwin', style: tt.headlineSmall),
      const SizedBox(height: 4),
      Text(
        'Misure antropometriche, gemello digitale del corpo e stime di rischio cardiovascolare; HRV, ECG e biofeedback.',
        style: tt.bodyMedium,
      ),
      const SizedBox(height: 16),
      Text('Compilazione', style: tt.titleMedium),
      const SizedBox(height: 4),
      _riga(tt, 'Build', kBuildNumero.isEmpty ? 'non indicata (versione web o compilazione locale)' : kBuildNumero),
      _riga(tt, 'Compilata il', data.isEmpty ? 'non disponibile' : data),
      _riga(tt, 'Commit', commit.isEmpty ? 'non disponibile' : commit),
      _riga(tt, 'Piattaforma', _piattaforma()),
      const SizedBox(height: 16),
      Text('Autore', style: tt.titleMedium),
      const SizedBox(height: 4),
      _riga(tt, 'Ideazione', 'Giuseppe Cardillo'),
      _riga(tt, 'Laboratorio', 'MEDyLAB srl'),
      _riga(tt, 'Sviluppo', 'scritta con l\'assistenza di Claude (Anthropic)'),
      const SizedBox(height: 16),
      Text('Avvertenze', style: tt.titleMedium),
      const SizedBox(height: 4),
      Text(
        'Gli esiti sono stime informative, non una diagnosi e non sostituiscono il parere del medico. '
        'L\'app non invia dati a nessun server: restano sul dispositivo (o nel browser), salvo ciò che esporti o condividi tu.',
        style: tt.bodyMedium,
      ),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          onPressed: () => launchUrl(Uri.parse(_repo), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.code),
          label: const Text('Codice sorgente'),
        ),
        OutlinedButton.icon(
          onPressed: () => showLicensePage(
            context: context,
            applicationName: 'Somatwin',
            applicationLegalese: 'Giuseppe Cardillo, MEDyLAB srl',
          ),
          icon: const Icon(Icons.description_outlined),
          label: const Text('Licenze open source'),
        ),
      ]),
    ]);
  }
}
