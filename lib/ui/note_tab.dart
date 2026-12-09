import 'package:flutter/material.dart';

/// Scheda con le note di metodo: spiegano come leggere i grafici senza appesantire le altre schede.
class NoteTab extends StatelessWidget {
  const NoteTab({super.key});

  static const List<(String, String)> _risonanza = [
    (
      'Protocollo',
      'Cinque ritmi da 6.5 a 4.5 atti/min, sul modello del protocollo a gradini di Lehrer. '
          'Ogni gradino dura circa 3 minuti, completati a respiri interi (180–187 s): così il ritmo cambia a espirazione finita. '
          'Si analizza ogni gradino tranne i primi 50 s, di assestamento al nuovo ritmo.',
    ),
    (
      'Gradino valido e ritmo candidato',
      'Un gradino è valido se ha dati sufficienti, almeno 120 s analizzabili e un respiro misurato entro 1 atto/min dal pacer. '
          'Servono almeno tre gradini validi. Il candidato è il ritmo che rende alte sia la potenza LF sia l\'ampiezza picco-valle della frequenza cardiaca, '
          'ciascuna rapportata al massimo dei gradini validi.',
    ),
    (
      'Spettro per gradino',
      'In orizzontale la frequenza in Hz (0,1 Hz sono 6 respiri al minuto); in verticale quanta oscillazione c\'è a quella frequenza, con la stessa scala per tutti i gradini. '
          'La linea verticale è il ritmo del pacer e la fascia colorata il suo intorno (±0,015 Hz). Un picco sulla linea vuol dire che il cuore segue il respiro guidato. '
          'Con circa 130 s la risoluzione dello spettro è di 0,008 Hz: la stessa distanza che separa due ritmi vicini. '
          'Per questo si misura la potenza nella fascia del pacer e non la posizione del picco.',
    ),
    (
      'Tabella dei gradini',
      'RMSSD e SDNN sono calcolati sul tratto analizzato. Al pacer è la potenza nella fascia del pacer. '
          'La quota è la sua percentuale sulla potenza totale da 0,003 a 0,4 Hz. '
          'L\'asterisco segna un gradino in cui il respiro misurato non segue il pacer: non entra nella scelta del ritmo.',
    ),
    (
      'Poincaré',
      'Ogni intervallo RR contro il successivo (ms), con gli stessi assi in tutte le tessere. L\'ellisse è a una deviazione standard: '
          'SD1 misura la variabilità da un battito al successivo e SD2 quella lungo la diagonale. '
          'Con un respiro lento e regolare la nuvola si dispone a ellisse e cresce con l\'ampiezza dell\'oscillazione. '
          'Dice poco di più di RMSSD e SDNN: serve per vedere la forma.',
    ),
    (
      'Spettrogramma',
      'Il colore è la potenza (dal viola al giallo) tra 0,04 e 0,16 Hz e la linea tratteggiata è il ritmo del pacer in ogni gradino. '
          'Finestre di 64 s sovrapposte al 90%: la risoluzione in frequenza è di 0,016 Hz, circa il doppio della distanza fra due ritmi vicini. '
          'Ai cambi di gradino la banda si sfuma per circa un minuto. Mostra se la potenza segue il pacer lungo la seduta e non separa i ritmi adiacenti.',
    ),
    (
      'Limiti',
      'La letteratura non indica un ritmo migliore in assoluto e il risultato di una seduta può cambiare da un giorno all\'altro. '
          'Con circa due minuti per ritmo le differenze piccole fra ritmi vicini non vanno lette come reali: è un\'indicazione, non una misura definitiva.',
    ),
  ];

  static const List<(String, String)> _ecg = [
    (
      'Riferimenti',
      'Le soglie di PR, QRS, QTc e punto J vengono dal consenso internazionale sull\'ECG negli atleti (Drezner, Sharma e altri, Br J Sports Med 2017;51:704). '
          'Valgono per l\'ECG a 12 derivazioni: qui sono applicate a una derivazione sola, quindi sono un\'indicazione e non un giudizio.',
    ),
    (
      'Onde R, P e T',
      'Per le ampiezze di queste onde il consenso non dà intervalli di normalità ma soglie che fanno scattare una valutazione, definite su più derivazioni. '
          'Ipertrofia sinistra: S in V1 più la R maggiore in V5 o V6 oltre 3,5 mV. Ipertrofia destra: R in V1 più la S maggiore in V5 o V6 oltre 10,5 mV. '
          'Nell\'atleta il solo criterio di voltaggio è un reperto normale. '
          'Per la P compare P ≥ 2,5 mm in II e aVF (ingrandimento atriale destro). '
          'Per la T: inversione di almeno 1 mm in due o più derivazioni contigue, escluse aVR, III e V1. '
          'La fascia registra una sola derivazione: queste soglie non si applicano e per R, P e T non è indicato nessun riferimento.',
    ),
  ];

  Widget _sezione(TextTheme tt, String titolo, List<(String, String)> voci) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titolo, style: tt.titleLarge),
          for (final (t, testo) in voci) ...[
            const SizedBox(height: 16),
            Text(t, style: tt.titleSmall),
            const SizedBox(height: 4),
            Text(testo, style: tt.bodyMedium),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _sezione(tt, 'ECG', _ecg),
      const SizedBox(height: 24),
      _sezione(tt, 'Test di risonanza', _risonanza),
    ]);
  }
}
