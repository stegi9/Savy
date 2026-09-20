import 'formatters.dart';

/// Il giorno da cui Savy tiene i movimenti.
///
/// Deve coincidere con MOVIMENTI_DAL del backend, che rifiuta le date
/// precedenti: qui serve solo a non proporle nei calendari e nei mesi.
final DateTime kMovimentiDal = DateTime(2026, 8, 1);

/// Un intervallo di giorni, estremi compresi.
typedef Periodo = ({DateTime dal, DateTime al});

DateTime inizioMese(DateTime d) => DateTime(d.year, d.month);

/// L'ultimo giorno del mese: il giorno zero del mese dopo.
DateTime fineMese(DateTime d) => DateTime(d.year, d.month + 1, 0);

Periodo meseIntero(DateTime d) => (dal: inizioMese(d), al: fineMese(d));

bool stessoMese(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month;

/// I mesi in cui possono esserci movimenti, dal più recente.
List<DateTime> mesiDisponibili({DateTime? oggi}) {
  final ultimo = inizioMese(oggi ?? DateTime.now());
  final mesi = <DateTime>[];
  for (var m = ultimo;
      !m.isBefore(inizioMese(kMovimentiDal));
      m = DateTime(m.year, m.month - 1)) {
    mesi.add(m);
  }
  return mesi.isEmpty ? [ultimo] : mesi;
}

/// Il primo e l'ultimo giorno di un anno.
Periodo annoIntero(int anno) =>
    (dal: DateTime(anno), al: DateTime(anno, 12, 31));

/// Gli anni in cui possono esserci movimenti, dal più recente.
List<int> anniDisponibili({DateTime? oggi}) {
  final ultimo = (oggi ?? DateTime.now()).year;
  return [
    for (var a = ultimo; a >= kMovimentiDal.year; a--) a,
  ];
}

/// «2026-09-01», come lo vuole il backend.
String isoGiorno(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// «Settembre», o «Settembre 2025» se non è l'anno in corso.
String nomeMese(DateTime mese, {DateTime? oggi}) {
  final nome = Fmt.capitalize(Fmt.month(mese.month));
  return mese.year == (oggi ?? DateTime.now()).year
      ? nome
      : '$nome ${mese.year}';
}

/// «1 – 30 settembre 2026», «28 agosto – 3 settembre 2026».
String etichettaPeriodo(Periodo p) {
  final dal = p.dal;
  final al = p.al;
  if (dal.year != al.year) {
    return '${Fmt.dayMonth(dal)} ${dal.year} – ${Fmt.dayMonth(al)} ${al.year}';
  }
  if (dal.month != al.month) {
    return '${Fmt.dayMonth(dal)} – ${Fmt.dayMonth(al)} ${al.year}';
  }
  if (dal.day == al.day) return '${Fmt.dayMonth(dal)} ${dal.year}';
  return '${dal.day} – ${Fmt.dayMonth(al)} ${al.year}';
}
