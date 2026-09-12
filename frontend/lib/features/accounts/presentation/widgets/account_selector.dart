import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/account_model.dart';
import '../providers/accounts_provider.dart';

/// Selettore del conto da usare come filtro.
///
/// Compare solo quando i conti sono più di uno: con un conto solo sarebbe un
/// controllo che non fa niente, e occuperebbe spazio in cima a ogni schermata.
class AccountFilterBar extends ConsumerWidget {
  /// Chiamata quando la scelta cambia. Null significa "tutti i conti".
  final ValueChanged<String?>? onChanged;

  const AccountFilterBar({super.key, this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conti = ref.watch(activeAccountsProvider);
    if (conti.length < 2) return const SizedBox.shrink();

    final selezionato = ref.watch(selectedAccountProvider);
    final theme = Theme.of(context);

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _Pillola(
            etichetta: 'Tutti',
            selezionata: selezionato == null,
            colore: theme.colorScheme.primary,
            onTap: () {
              ref.read(selectedAccountProvider.notifier).state = null;
              onChanged?.call(null);
            },
          ),
          ...conti.map(
            (c) => _Pillola(
              etichetta: c.name,
              icona: c.displayIcon,
              selezionata: selezionato == c.id,
              colore: c.displayColor,
              onTap: () {
                ref.read(selectedAccountProvider.notifier).state = c.id;
                onChanged?.call(c.id);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Pillola extends StatelessWidget {
  final String etichetta;
  final IconData? icona;
  final bool selezionata;
  final Color colore;
  final VoidCallback onTap;

  const _Pillola({
    required this.etichetta,
    required this.selezionata,
    required this.colore,
    required this.onTap,
    this.icona,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selezionata
            ? colore.withValues(alpha: 0.14)
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: selezionata ? colore : AppColors.divider,
                width: selezionata ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icona != null) ...[
                  Icon(icona, size: 15, color: selezionata ? colore : null),
                  const SizedBox(width: 6),
                ],
                Text(
                  etichetta,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: selezionata ? FontWeight.w600 : FontWeight.w400,
                    color: selezionata ? colore : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Menu a discesa per scegliere il conto in un modulo.
///
/// Diverso dal filtro: qui la scelta è obbligatoria, perché un movimento
/// deve pur incidere su qualche conto.
class AccountDropdown extends ConsumerWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;
  final String? escludi;

  const AccountDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Conto',
    this.escludi,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conti = ref
        .watch(activeAccountsProvider)
        .where((c) => c.id != escludi)
        .toList(growable: false);

    if (conti.isEmpty) {
      return const SizedBox.shrink();
    }

    // Il valore selezionato può non essere più fra le scelte, per esempio
    // dopo aver scelto lo stesso conto come destinazione: senza questo
    // controllo il menu andrebbe in errore.
    final corrente = conti.any((c) => c.id == value) ? value : null;

    return DropdownButtonFormField<String>(
      initialValue: corrente,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: conti
          .map(
            (c) => DropdownMenuItem(
              value: c.id,
              child: Row(
                children: [
                  Icon(c.displayIcon, size: 18, color: c.displayColor),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(c.name, overflow: TextOverflow.ellipsis)),
                  Text(
                    NumberFormat.currency(locale: 'it_IT', symbol: '€')
                        .format(c.currentBalance),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          )
          .toList(growable: false),
      onChanged: onChanged,
    );
  }
}

/// Riga orizzontale con il saldo di ogni conto, per la dashboard.
class AccountBalanceStrip extends ConsumerWidget {
  final ValueChanged<String?>? onTap;

  const AccountBalanceStrip({super.key, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conti = ref.watch(activeAccountsProvider);
    if (conti.isEmpty) return const SizedBox.shrink();

    final selezionato = ref.watch(selectedAccountProvider);
    final valuta = NumberFormat.currency(locale: 'it_IT', symbol: '€');

    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: conti.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final conto = conti[i];
          final attivo = selezionato == conto.id;
          return _SchedaConto(
            conto: conto,
            attivo: attivo,
            valuta: valuta,
            onTap: () {
              // Toccare il conto già selezionato torna alla vista d'insieme:
              // evita di dover cercare un pulsante "tutti" separato.
              final nuovo = attivo ? null : conto.id;
              ref.read(selectedAccountProvider.notifier).state = nuovo;
              onTap?.call(nuovo);
            },
          );
        },
      ),
    );
  }
}

class _SchedaConto extends StatelessWidget {
  final Account conto;
  final bool attivo;
  final NumberFormat valuta;
  final VoidCallback onTap;

  const _SchedaConto({
    required this.conto,
    required this.attivo,
    required this.valuta,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final negativo = conto.currentBalance < 0;

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 150,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: attivo ? conto.displayColor : AppColors.divider,
              width: attivo ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: conto.displayColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(conto.displayIcon,
                        size: 16, color: conto.displayColor),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      conto.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                valuta.format(conto.currentBalance),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  // Un saldo negativo si riconosce dal colore, non solo dal
                  // segno meno, che a colpo d'occhio sfugge.
                  color: negativo ? AppColors.errorText : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
