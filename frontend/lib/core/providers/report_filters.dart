import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/formatters.dart';
import '../utils/periodi.dart';

/// Come si sceglie il periodo del report.
enum ModoPeriodo { mese, anno, intervallo }

/// Cosa il report sta guardando: quando, e quali categorie.
///
/// Uno stato solo, condiviso dal report, dall'analisi approfondita e
/// dalle categorie: scelto il 2026 nel report, l'analisi parla del 2026 e
/// le categorie mostrano quanto si è speso nel 2026. Prima ognuna di
/// queste schermate aveva la sua idea di «adesso», e i numeri che si
/// leggevano una accanto all'altra non erano confrontabili.
class FiltriReport {
  final ModoPeriodo modo;

  /// Il mese scelto, sempre il primo giorno. Vale in [ModoPeriodo.mese].
  final DateTime mese;

  /// L'anno scelto. Vale in [ModoPeriodo.anno].
  final int anno;

  /// L'intervallo scelto a mano. Vale in [ModoPeriodo.intervallo].
  final Periodo intervallo;

  /// Le categorie da tenere; vuoto significa tutte. «none» sono i
  /// movimenti senza categoria, come nel resto dell'app.
  final Set<String> categorie;

  const FiltriReport({
    required this.modo,
    required this.mese,
    required this.anno,
    required this.intervallo,
    this.categorie = const {},
  });

  factory FiltriReport.iniziale({DateTime? oggi}) {
    final giorno = oggi ?? DateTime.now();
    return FiltriReport(
      modo: ModoPeriodo.mese,
      mese: inizioMese(giorno),
      anno: giorno.year,
      intervallo: meseIntero(giorno),
    );
  }

  /// I giorni che il report copre, qualunque sia il modo scelto.
  Periodo get periodo => switch (modo) {
        ModoPeriodo.mese => meseIntero(mese),
        ModoPeriodo.anno => annoIntero(anno),
        ModoPeriodo.intervallo => intervallo,
      };

  /// Come si chiama questo periodo, per i sottotitoli: «Settembre 2026»,
  /// «2026», «3 – 18 settembre 2026».
  String get etichetta => switch (modo) {
        ModoPeriodo.mese => Fmt.monthYear(mese),
        ModoPeriodo.anno => '$anno',
        ModoPeriodo.intervallo => etichettaPeriodo(intervallo),
      };

  /// Vero quando il periodo non è ancora finito: solo allora ha senso
  /// parlare di proiezioni e di «finora».
  bool get inCorso {
    final oggi = DateTime.now();
    final fine = periodo.al;
    return !fine.isBefore(DateTime(oggi.year, oggi.month, oggi.day));
  }

  /// Le categorie come le vuole il backend: null significa tutte.
  List<String>? get categorieRichieste =>
      categorie.isEmpty ? null : categorie.toList();

  FiltriReport copyWith({
    ModoPeriodo? modo,
    DateTime? mese,
    int? anno,
    Periodo? intervallo,
    Set<String>? categorie,
  }) =>
      FiltriReport(
        modo: modo ?? this.modo,
        mese: mese ?? this.mese,
        anno: anno ?? this.anno,
        intervallo: intervallo ?? this.intervallo,
        categorie: categorie ?? this.categorie,
      );

  @override
  bool operator ==(Object other) =>
      other is FiltriReport &&
      other.modo == modo &&
      other.mese == mese &&
      other.anno == anno &&
      other.intervallo.dal == intervallo.dal &&
      other.intervallo.al == intervallo.al &&
      other.categorie.length == categorie.length &&
      other.categorie.containsAll(categorie);

  @override
  int get hashCode => Object.hash(
        modo,
        mese,
        anno,
        intervallo.dal,
        intervallo.al,
        Object.hashAllUnordered(categorie),
      );
}

class FiltriReportNotifier extends Notifier<FiltriReport> {
  @override
  FiltriReport build() => FiltriReport.iniziale();

  void mese(DateTime mese) =>
      state = state.copyWith(modo: ModoPeriodo.mese, mese: inizioMese(mese));

  void anno(int anno) =>
      state = state.copyWith(modo: ModoPeriodo.anno, anno: anno);

  void intervallo(Periodo periodo) =>
      state = state.copyWith(modo: ModoPeriodo.intervallo, intervallo: periodo);

  /// Cambia solo il modo, tenendo le scelte già fatte negli altri: chi
  /// torna su «Mese» ritrova il mese di prima, non quello di oggi.
  void modo(ModoPeriodo modo) => state = state.copyWith(modo: modo);

  void categorie(Set<String> categorie) =>
      state = state.copyWith(categorie: Set.unmodifiable(categorie));

  void alterna(String categoria) {
    final nuove = Set<String>.from(state.categorie);
    if (!nuove.remove(categoria)) nuove.add(categoria);
    categorie(nuove);
  }

  /// Torna al mese in corso, con tutte le categorie.
  void azzera() => state = FiltriReport.iniziale();
}

final reportFiltersProvider =
    NotifierProvider<FiltriReportNotifier, FiltriReport>(
        FiltriReportNotifier.new);

/// I giorni che il report sta guardando.
///
/// Lo osservano le schermate che devono restare allineate al report senza
/// interessarsi di come il periodo è stato scelto.
final reportPeriodProvider =
    Provider<Periodo>((ref) => ref.watch(reportFiltersProvider).periodo);
