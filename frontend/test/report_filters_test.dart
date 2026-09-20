import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/report_filters.dart';
import 'package:savy_frontend/core/utils/periodi.dart';

void main() {
  final base = FiltriReport.iniziale(oggi: DateTime(2026, 9, 20));

  test('si parte dal mese in corso, con tutte le categorie', () {
    expect(base.modo, ModoPeriodo.mese);
    expect(base.periodo, (dal: DateTime(2026, 9), al: DateTime(2026, 9, 30)));
    expect(base.categorieRichieste, isNull);
  });

  test('un anno copre dodici mesi', () {
    final anno = base.copyWith(modo: ModoPeriodo.anno, anno: 2026);
    expect(anno.periodo, (dal: DateTime(2026), al: DateTime(2026, 12, 31)));
    expect(anno.etichetta, '2026');
  });

  test('un intervallo scelto a mano si descrive da sé', () {
    final scelto = base.copyWith(
      modo: ModoPeriodo.intervallo,
      intervallo: (dal: DateTime(2026, 8, 28), al: DateTime(2026, 9, 3)),
    );
    expect(scelto.etichetta, '28 agosto – 3 settembre 2026');
  });

  test('cambiare modo non perde le scelte degli altri modi', () {
    final filtri = base
        .copyWith(modo: ModoPeriodo.mese, mese: DateTime(2026, 8))
        .copyWith(modo: ModoPeriodo.anno, anno: 2026)
        .copyWith(modo: ModoPeriodo.mese);
    expect(filtri.periodo, meseIntero(DateTime(2026, 8)));
  });

  group('periodo in corso', () {
    test('il mese di oggi lo è', () {
      expect(FiltriReport.iniziale().inCorso, isTrue);
    });

    test('un mese passato non lo è', () {
      // Su un periodo chiuso non c'è niente da proiettare, ed è questa
      // proprietà a decidere se la proiezione va mostrata.
      final vecchio = FiltriReport.iniziale()
          .copyWith(mese: DateTime(2026, 1), modo: ModoPeriodo.mese);
      expect(vecchio.inCorso, isFalse);
    });
  });

  group('categorie', () {
    test('nessuna scelta significa tutte', () {
      expect(base.copyWith(categorie: const {}).categorieRichieste, isNull);
    });

    test('le categorie scelte arrivano al server', () {
      final filtri = base.copyWith(categorie: const {'a', 'none'});
      expect(filtri.categorieRichieste, containsAll(['a', 'none']));
    });
  });
}
