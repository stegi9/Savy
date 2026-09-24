import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/data/models/account_model.dart';
import '../../data/models/transaction_model.dart';

/// I movimenti divisi per giorno, dal più recente.
List<(DateTime, List<TransactionModel>)> perGiorno(
    List<TransactionModel> movimenti) {
  final gruppi = <DateTime, List<TransactionModel>>{};
  for (final t in movimenti) {
    final d = t.transactionDate;
    gruppi.putIfAbsent(DateTime(d.year, d.month, d.day), () => []).add(t);
  }
  final giorni = gruppi.keys.toList()..sort((a, b) => b.compareTo(a));
  return [for (final g in giorni) (g, gruppi[g]!)];
}

/// Chiede conferma ed elimina un movimento. Vero se è stato eliminato.
Future<bool> eliminaMovimento(
  BuildContext context,
  WidgetRef ref,
  TransactionModel t,
) async {
  final conferma = await savyConfirm(
    context,
    title: 'Eliminare il movimento?',
    message: '«${t.title}» sparisce dall\'elenco e dai saldi. '
        'L\'operazione non si annulla.',
    confirmLabel: 'Elimina',
    destructive: true,
  );
  if (!conferma) return false;

  try {
    await ref.read(apiClientProvider).deleteTransaction(t.id);
    aggiornaDopoMovimento(ref);
    if (context.mounted) savySnack(context, 'Movimento eliminato');
    return true;
  } catch (e) {
    if (context.mounted) savySnack(context, savyErrorMessage(e), error: true);
    return false;
  }
}

/// I movimenti di un giorno, in una scheda, con il totale del giorno.
class TransactionDayGroup extends StatelessWidget {
  final DateTime giorno;
  final List<TransactionModel> movimenti;
  final Map<String, Map<String, dynamic>> categorie;

  /// Vuota quando c'è un conto solo: scriverlo su ogni riga sarebbe rumore.
  final Map<String, Account> conti;
  final String? contoSelezionato;
  final ValueChanged<TransactionModel> onTap;
  final Future<bool> Function(TransactionModel) onElimina;

  /// Segna un movimento come visto. Solo nella revisione: ogni riga ha il
  /// suo «va bene», e trascinarla verso destra fa lo stesso.
  final ValueChanged<TransactionModel>? onVisto;

  /// Quelli appena segnati come visti, prima che la lista si ricarichi.
  final Set<String> vistiOra;

  const TransactionDayGroup({
    super.key,
    required this.giorno,
    required this.movimenti,
    required this.categorie,
    required this.conti,
    required this.contoSelezionato,
    required this.onTap,
    required this.onElimina,
    this.onVisto,
    this.vistiOra = const {},
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    var totale = 0.0;
    for (final t in movimenti) {
      if (t.transactionType == 'income') totale += t.amount;
      if (t.transactionType == 'expense') totale -= t.amount;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    Fmt.dayHeader(giorno).toUpperCase(),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: p.ink3,
                    ),
                  ),
                ),
                if (totale != 0)
                  Text(
                    Fmt.euro(totale, signed: true),
                    style: TextStyle(fontSize: 12.5, color: p.ink3),
                  ),
              ],
            ),
          ),
          SavyCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < movimenti.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.stroke),
                  TransactionRow(
                    movimento: movimenti[i],
                    categoria: categorie[movimenti[i].categoryId],
                    conto: conti[movimenti[i].accountId],
                    contoSelezionato: contoSelezionato,
                    onTap: () => onTap(movimenti[i]),
                    onElimina: () => onElimina(movimenti[i]),
                    daRivedere: movimenti[i].daRivedere &&
                        !vistiOra.contains(movimenti[i].id),
                    onVisto:
                        onVisto == null ? null : () => onVisto!(movimenti[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Un movimento: icona della categoria, nome, categoria e conto, importo.
///
/// Toccandolo si modifica; trascinandolo verso sinistra si elimina. Nella
/// revisione, trascinandolo verso destra si segna come visto.
class TransactionRow extends StatelessWidget {
  final TransactionModel movimento;
  final Map<String, dynamic>? categoria;
  final Account? conto;
  final String? contoSelezionato;
  final VoidCallback onTap;
  final Future<bool> Function() onElimina;

  /// Arrivato dalla banca o da un file e non ancora guardato: un punto
  /// accanto al nome lo distingue da quelli già controllati.
  final bool daRivedere;

  /// Segna il movimento come visto; c'è solo nella revisione.
  final VoidCallback? onVisto;

  const TransactionRow({
    super.key,
    required this.movimento,
    required this.categoria,
    required this.conto,
    required this.contoSelezionato,
    required this.onTap,
    required this.onElimina,
    this.daRivedere = false,
    this.onVisto,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final t = movimento;
    final trasferimento = t.transactionType == 'transfer';
    final daCategorizzare =
        !trasferimento && (t.needsReview || t.categoryId == null);

    // Un trasferimento visto dal conto che lo riceve è un'entrata.
    final inEntrata = t.transactionType == 'income' ||
        (trasferimento &&
            contoSelezionato != null &&
            contoSelezionato == t.transferAccountId);
    final inUscita = t.transactionType == 'expense' ||
        (trasferimento &&
            contoSelezionato != null &&
            contoSelezionato == t.accountId);

    final coloreTessera = trasferimento
        ? AppColors.primary
        : Fmt.hexColor(
            categoria?['color'] as String? ?? t.categoryColor,
            fallback: t.transactionType == 'income' ? p.positive : p.ink3,
          );
    final icona = trasferimento
        ? Icons.swap_horiz_rounded
        : categoria != null || t.categoryIcon != null
            ? CategoryIcons.of(categoria?['icon'] as String? ?? t.categoryIcon)
            : (t.transactionType == 'income'
                ? Icons.south_west_rounded
                : Icons.north_east_rounded);

    final etichetta = trasferimento
        ? 'Trasferimento'
        : daCategorizzare
            ? 'Da categorizzare'
            : (categoria?['name'] as String? ?? t.categoryName ?? 'Categoria');

    final elimina = Container(
      color: AppColors.negative,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 22),
      child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
    );

    return Dismissible(
      key: ValueKey('tx_${t.id}'),
      direction: onVisto != null
          ? DismissDirection.horizontal
          : DismissDirection.endToStart,
      confirmDismiss: (verso) async {
        if (verso == DismissDirection.startToEnd) {
          // La riga esce dalla revisione subito: chi la segna ha già
          // deciso, e l'annullamento sta nel messaggio che segue.
          onVisto?.call();
          return true;
        }
        return onElimina();
      },
      background: onVisto != null
          ? Container(
              color: p.positive,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 22),
              child: const Icon(Icons.check_rounded, color: Colors.white),
            )
          : elimina,
      secondaryBackground: onVisto != null ? elimina : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              SavyIconTile(
                icon: icona,
                color: coloreTessera,
                size: 40,
                radius: 13,
                iconSize: 19,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Nella revisione sono tutti da vedere: il punto
                        // servirebbe solo a ripeterlo.
                        if (daRivedere && onVisto == null) ...[
                          Semantics(
                            key: const ValueKey('da-rivedere'),
                            label: 'da rivedere',
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: AppColors.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            etichetta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: daCategorizzare
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: daCategorizzare ? p.warn : p.ink3,
                            ),
                          ),
                        ),
                        if (conto != null) ...[
                          Container(
                            width: 3,
                            height: 3,
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                                color: p.ink3, shape: BoxShape.circle),
                          ),
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: conto!.displayColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              conto!.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: p.ink3),
                            ),
                          ),
                        ],
                        // Da dove è arrivato: con banca, file e movimenti a
                        // mano sullo stesso conto, è l'unico modo di capire
                        // quale di due righe simili è quella vera.
                        if (t.source == 'bank' || t.source == 'file') ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: t.source == 'bank'
                                ? 'Arrivato dalla banca'
                                : 'Importato da un estratto conto',
                            child: Icon(
                              t.source == 'bank'
                                  ? Icons.account_balance_rounded
                                  : Icons.description_outlined,
                              size: 12,
                              color: p.ink3,
                              semanticLabel: t.source == 'bank'
                                  ? 'dalla banca'
                                  : 'da estratto conto',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                inEntrata
                    ? Fmt.euro(t.amount, signed: true)
                    : inUscita
                        ? Fmt.euro(-t.amount)
                        : Fmt.euro(t.amount),
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: inEntrata ? p.positive : (inUscita ? p.ink : p.ink2),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (onVisto != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Va bene così',
                  onPressed: onVisto,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.check_circle_outline_rounded,
                      color: p.positive),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
