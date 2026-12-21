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
      'Cicli per gradino',
      'Per ogni gradino valido la frequenza cardiaca è ricostruita a 4 Hz e tagliata in segmenti lunghi quanto un periodo del pacer, a partire da ogni picco. '
          'L\'ampiezza di un ciclo è la media dei due picchi che lo delimitano meno la valle in mezzo. Il picco si cerca con la stessa regola dell\'HRV fasico.',
    ),
    (
      'Spettro per gradino',
      'In orizzontale la frequenza in Hz (0.1 Hz sono 6 respiri al minuto); in verticale quanta oscillazione c\'è a quella frequenza, con la stessa scala per tutti i gradini. '
          'La linea verticale è il ritmo del pacer e la fascia colorata il suo intorno (±0.015 Hz). Un picco sulla linea vuol dire che il cuore segue il respiro guidato. '
          'Con circa 130 s la risoluzione dello spettro è di 0.008 Hz: la stessa distanza che separa due ritmi vicini. '
          'Per questo si misura la potenza nella fascia del pacer e non la posizione del picco.',
    ),
    (
      'Tabella dei gradini',
      'Al pacer è la potenza nella fascia del pacer, calcolata sul tratto analizzato. '
          'La quota è la sua percentuale sulla potenza totale da 0.003 a 0.4 Hz. '
          'L\'asterisco segna un gradino in cui il respiro misurato non segue il pacer: non entra nella scelta del ritmo.',
    ),
    (
      'Incertezza e ritmi compatibili',
      'Per ogni gradino si ricampionano con ripetizione i cicli respiratori (2000 volte) e si ricalcola il punteggio: ampiezza picco-valle e varianza della frequenza cardiaca nel ciclo, '
          'ciascuna rapportata al massimo tra i gradini. La varianza per ciclo sta al posto della potenza LF, che si calcola solo su tutto il tratto: il criterio è vicino a quello della scelta del candidato, non identico. '
          'La colonna «massimo» è la quota dei ricampionamenti in cui il ritmo ha il punteggio più alto; sono compatibili i ritmi con almeno il 5%. '
          'Con 10-14 cicli per gradino l\'insieme è in genere largo: dice quali ritmi la seduta non riesce a distinguere dal migliore. L\'intervallo al 95% è sull\'ampiezza media dei cicli.',
    ),
    (
      'Confronto tra sedute',
      'Elenca le sedute con il candidato e i ritmi compatibili di ciascuna. Sotto 8 sedute complete (con tutti e cinque i gradini utilizzabili) mostra i ritmi compatibili in tutte. '
          'Da 8 sedute ricampiona le sedute: per ognuna il punteggio di ogni ritmo è rapportato al suo massimo, si media, e restano compatibili i ritmi la cui differenza dal migliore ha un intervallo al 95% che contiene lo zero. '
          'Le sedute della stessa persona non sono indipendenti in senso stretto: è una stima, non una misura.',
    ),
    (
      'Limiti',
      'La letteratura non indica un ritmo migliore in assoluto e il risultato di una seduta può cambiare da un giorno all\'altro. '
          'Con circa due minuti per ritmo le differenze piccole fra ritmi vicini non vanno lette come reali: è un\'indicazione, non una misura definitiva.',
    ),
  ];

  static const List<(String, String)> _glicemia = [
    (
      'Formule',
      'Formule di GVC-Calc. LBGI, HBGI, ADRR, GRADE e M-value sono nella versione rGV, il Lability Index con k = 60 minuti. '
          'Le misure sono calcolate su una griglia a 5 minuti: le lacune fino a 15 minuti sono interpolate.',
    ),
    (
      'Non diabetici: Hill 2011',
      'Riferimenti per soggetti non diabetici: Hill NR et al., Diabetes Technol Ther 2011;13:921-928, '
          'doi 10.1089/dia.2010.0247, media ± 2 SD su 70 soggetti senza diabete e al massimo 72 ore di monitoraggio. '
          'Sono intervalli indicativi, non soglie.',
    ),
    (
      'Non diabetici: Shah 2019',
      'Coorte non diabetica: Shah VN et al., J Clin Endocrinol Metab 2019;104:4356-4364, doi 10.1210/jc.2018-02763, '
          '153 persone non diabetiche, sensore Dexcom G6, fino a 10 giorni. Media, SD e CV sono media ± SD della coorte, i tempi mediana (IQR). '
          'È la descrizione di una coorte, non un intervallo di riferimento. La quota tra 70 e 139 mg/dL è calcolata solo per questo confronto.',
    ),
    (
      'Poincaré',
      'Ellisse di Poincaré: SD1² = ½·SD(ΔG)², SD2² = 2·SD² − SD1², AFE = π·SD1·SD2, SFE = SD2/SD1 (Crenier et al., '
          'Diabetes Technol Ther 2014;16:247-254, doi 10.1089/dia.2013.0241; lag 60 minuti; valori di confronto: media ± SD di 7 sani). '
          'L\'area a 15 minuti segue Montaser R et al., J Clin Endocrinol Metab 2025, doi 10.1210/clinem/dgae379 (medie di coorte, Dexcom). '
          'Il risultato dipende molto dal lag. Nessuna soglia: nello studio di Crenier SFE era inversamente correlato agli episodi sotto 70 mg/dL '
          'nel diabete di tipo 1, ma più alto nei pazienti che nei sani, e non è un indicatore di rischio per il singolo.',
    ),
    (
      'Asimmetria e variazioni rapide',
      'Asimmetria: gli indici di Porta e Guzik vengono dalla variabilità cardiaca (Porta et al. 2006; Guzik et al., Biomed Tech 2006); '
          'per il glucosio non risultano applicazioni né valori di riferimento, quindi sono solo descrittivi. Porta = quota di discese tra le variazioni non nulle, '
          'Guzik = quota della somma dei quadrati delle distanze dalla bisettrice che cade nelle salite; 50% indica simmetria. '
          'Variazioni rapide: Christensen et al., J Diabetes Sci Technol 2024;18:795-799, doi 10.1177/19322968241255127, 159 adulti con diabete di tipo 1; '
          'qui calcolate su finestre sovrapposte della griglia a 5 minuti. Nessuna soglia validata.',
    ),
    (
      'Zone GRI',
      'Zone GRI: A 0-20, B 20-40, C 40-60, D 60-80, E 80-100 (Klonoff DC et al., J Diabetes Sci Technol 2023), '
          'ricavate su popolazioni con diabete.',
    ),
    (
      'Spike',
      'Spike: massimo locale di almeno 30 mg/dL sopra il minimo dei 90 minuti precedenti (Ginart P, Loesche M, '
          'medRxiv 2026, doi 10.64898/2026.11.03.26367126, preprint non sottoposto a revisione tra pari). '
          'La coorte Levels non è un intervallo di riferimento: include persone con prediabete e sensori diversi.',
    ),
    (
      'Sensore',
      'Un sensore sottocutaneo misura il glucosio interstiziale, con ritardo rispetto al capillare. '
          'Letture notturne molto basse possono essere artefatti da compressione.',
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
          'Ipertrofia sinistra: S in V1 più la R maggiore in V5 o V6 oltre 3.5 mV. Ipertrofia destra: R in V1 più la S maggiore in V5 o V6 oltre 10.5 mV. '
          'Nell\'atleta il solo criterio di voltaggio è un reperto normale. '
          'Per la P compare P ≥ 2.5 mm in II e aVF (ingrandimento atriale destro). '
          'Per la T: inversione di almeno 1 mm in due o più derivazioni contigue, escluse aVR, III e V1. '
          'La fascia registra una sola derivazione: queste soglie non si applicano e per R, P e T non è indicato nessun riferimento.',
    ),
    (
      'Limiti della misura',
      'Una sola derivazione a 130 Hz: gli intervalli hanno un\'incertezza di qualche millisecondo. '
          'La fine dell\'onda T non ha una definizione unica: qui è presa con il metodo della tangente, che dà QT un po\' più brevi del metodo della soglia, quindi QT e QTc vanno letti come indicativi. '
          'Punto J e tratto ST sono misurati rispetto alla riga isoelettrica prima del QRS, su una sola derivazione: non sono confrontabili con le soglie dell\'ECG a 12 derivazioni. '
          'Il respiro dal ritmo e quello dall\'ampiezza di R non sempre coincidono.',
    ),
    (
      'Battiti atipici',
      'I battiti atipici (ectopici, mancati, in più) sono riconosciuti con l\'algoritmo di Lipponen e Tarvainen (2019) e non entrano nelle misure di variabilità.',
    ),
  ];

  static const List<(String, String)> _hrv = [
    (
      'Metodo',
      'Intervalli RR in millisecondi dal file importato o dalla registrazione ECG. Battiti che si scostano di oltre il 20% dalla mediana mobile su 5 battiti '
          'sono sostituiti per interpolazione lineare. Una misura compare solo se la durata della lettura la rende valida: '
          'FC e IBI da 30 s; RMSSD, pNN50, HF e SD1 da 60 s; LF, SDNN, SD2, picco dominante, indice di Baevsky e coerenza da 120 s; '
          'VLF e potenza totale con VLF da 300 s; entropia campionaria da 200 battiti; DFA da circa 1000 battiti. '
          'RSA, E/I e coerenza si calcolano solo nel fasico, a respiro guidato. '
          'La classe della FC a riposo usa le tabelle di Pino Di Ionna (clinostatismo) e solo per il tonico. '
          'Non sono presenti altre fasce di riferimento, né giudizi clinici.',
    ),
    (
      'Spettro',
      'Spettro con il metodo di Welch su tacogramma ricampionato a 4 Hz (spline cubica). '
          'Le bande sono VLF, LF e HF; la VLF vale da 300 s. LF e HF normalizzate sono rapportate alla loro somma.',
    ),
    (
      'DFA',
      'Il grafico mostra la funzione di fluttuazione F(n) in scala log-log, con le rette il cui coefficiente è α1 (scale da 4 a 16 battiti) e α2 (da 16 a 64), su tutte le scale intere, come nelle righe Voss. '
          'Serve a vedere se i punti stanno su una retta: con 300 battiti α2 poggia su poche finestre non sovrapposte e va letta come indicativa.',
    ),
    (
      'Forma degli RR',
      'Un respiro guidato ampio basta da solo a dare due picchi alla distribuzione degli RR. Per questo la forma si confronta con quella attesa: '
          'si adatta ai battiti una sinusoide con deriva lineare e si costruiscono 300 serie finte con la stessa sinusoide e residui ricampionati a blocchi di 10 battiti, che ne conservano l\'autocorrelazione. '
          'Coefficiente di Sarle, valle tra i picchi e distanza tra i picchi sono dati con l\'intervallo atteso al 95%. Fuori intervallo vuol dire che la forma non è spiegata dall\'oscillazione adattata. '
          'Indicativo: una sola registrazione, nessuna correzione per i confronti multipli.',
    ),
    (
      'Respirazione e aritmia sinusale',
      'Hanno senso con respiro guidato a ritmo noto, quindi solo nel fasico. Nel tonico a respiro libero i cicli del tacogramma possono essere oscillazioni lente e non atti respiratori.',
    ),
    (
      'Riferimento Voss 2015',
      'Mediana [Q1-Q3] della coorte KORA S4 di persone sane (Voss et al., PLoS ONE 2015;10(3):e0118308, doi 10.1371/journal.pone.0118308), registrazioni di 5 minuti da supini. '
          '«Sotto Q1», «tra Q1 e Q3», «sopra Q3» indicano solo la posizione: per costruzione un quarto dei sani sta sotto Q1 e un quarto sopra Q3, '
          'non è un intervallo di normalità. Il tonico è da seduto: il confronto è indicativo. '
          'Le righe «(Voss)» usano la pipeline spettrale dell\'articolo e non sono fuse con quelle di Welch. '
          'La DFA segue il calcolo dell\'articolo, con tutte le scale intere, anche con meno di 1000 battiti dove la tabella principale la esclude.',
    ),
    (
      'Punteggio HRV',
      'Solo nel tonico, con sesso ed età dal profilo. Posiziona l\'RMSSD tra il 2° percentile (0) e il 98° (100) della propria fascia, '
          'con interpolazione lineare su ln RMSSD: 50 è circa la mediana ma non coincide con essa. Fuori dal 2°-98° il punteggio resta a 0 o a 100 e la tessera lo dice. '
          'Le quattro fasce (basso sotto 25, sotto la media 25-50, buono 50-75, eccellente da 75) sono di orientamento, non soglie validate. '
          'Qui si applicano al punteggio ancorato al riferimento, quindi «sotto la media» vuol dire sotto il centro dell\'intervallo dei coetanei dello stesso sesso. '
          'Non è un percentile: la fonte dà solo mediana, 2° e 98°. '
          'Riferimento: Tegegne et al., Eur J Prev Cardiol 2020;27(19):2191-2194, doi 10.1177/2047487319872567, coorte Lifelines, ECG a riposo di 10 secondi, RMSSD non corretto. '
          'La finestra è di 10 secondi e il nostro RMSSD è su 5 minuti: il confronto è indicativo. La posizione del soggetto non è indicata nel lavoro.',
    ),
    (
      'Frammentazione',
      'Modalità della scheda ECG: registrazione con la fascia di circa 20 minuti a respiro libero (almeno 200 battiti validi), separata dal tonico e non inviata all\'HRV. Un punto di inflessione è un battito in cui la variazione dell\'intervallo cambia segno o si annulla. '
          'PIP è la quota di punti di inflessione sul totale, con intervallo di confidenza al 95 % calcolato con il bootstrap a blocchi mobili (blocchi di 100 punti consecutivi, 2000 ripetizioni), che tiene conto del fatto che punti vicini non sono indipendenti. La lunghezza dei blocchi è una scelta di questa app: variazioni più lente di 100 battiti restano solo in parte coperte. '
          'I tratti sono sequenze di incrementi con lo stesso segno, corti se sotto 3 incrementi; PSS è la quota di incrementi che stanno in tratti corti. '
          'Gli intervalli corretti e quelli vicini sono esclusi. Il metodo è quello di Costa, Davis e Goldberger, Front Physiol 2017;8:255, doi 10.3389/fphys.2017.00255, '
          'descritto su registrazioni Holter di 24 ore: per i 5-20 minuti non esiste un riferimento pubblicato, quindi i valori sono descrittivi e non si confrontano con le tabelle di quel lavoro. '
          'L\'autocorrelazione delle inflessioni è descrittiva: dice a quanti battiti di distanza i punti di inflessione si assomigliano. Le linee tratteggiate (±1.96/√n) valgono solo per punti indipendenti e non sono un test affidabile con variazioni lente. Non esiste un\'interpretazione validata di questo grafico. Un rumore bianco dà PIP intorno al 67 %. PAS e IALS non sono mostrati.',
    ),
    (
      'Confronto tonico e fasico',
      'Letture fatte a ore, posture o condizioni diverse non sono confrontabili del tutto: RMSSD e FC variano con ora, postura, pasto e movimento. '
          'La variazione è (fasico − tonico) / tonico.',
    ),
    (
      'Storico',
      'La media settimanale di ln RMSSD con almeno 3 letture è l\'indicazione di Plews et al., Int J Sports Physiol Perform 2014. '
          'Nessuna soglia: conta la propria linea di base.',
    ),
  ];

  static const List<(String, String)> _bio = [
    (
      'Misure',
      'Sono le stesse misure del test fasico, sull\'intera sessione. Con respiro guidato LF e ampiezza dipendono dal ritmo scelto, quindi vanno confrontate tra sessioni con lo stesso schema, non tra schemi diversi. '
          'L\'ECG completo (battito medio, intervalli) è nella scheda ECG.',
    ),
    (
      'Tacogramma',
      'Il tempo si ricostruisce sommando gli intervalli RR, quindi è approssimato. Le linee verticali segnano l\'inizio di ogni ciclo di respiro (inspirazione).',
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
      _sezione(tt, 'Glicemia', _glicemia),
      const SizedBox(height: 24),
      _sezione(tt, 'HRV', _hrv),
      const SizedBox(height: 24),
      _sezione(tt, 'Test di risonanza', _risonanza),
      const SizedBox(height: 24),
      _sezione(tt, 'Biofeedback', _bio),
    ]);
  }
}
