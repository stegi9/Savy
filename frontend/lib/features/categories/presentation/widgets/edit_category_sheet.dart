import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';

/// Modifica di una categoria: nome, icona, colore e budget.
///
/// Vale anche per quelle create alla registrazione: sono un punto di
/// partenza, e ognuno le chiama e le colora come preferisce.
class EditCategorySheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> categoria;

  /// Colori già presi dalle altre categorie, in esadecimale maiuscolo.
  final Set<String> coloriUsati;

  const EditCategorySheet({
    super.key,
    required this.categoria,
    required this.coloriUsati,
  });

  @override
  ConsumerState<EditCategorySheet> createState() => _EditCategorySheetState();
}

class _EditCategorySheetState extends ConsumerState<EditCategorySheet> {
  late final _nome =
      TextEditingController(text: widget.categoria['name']?.toString() ?? '');
  late final _budget = TextEditingController(
    text: _num(widget.categoria['budget_monthly']) > 0
        ? _num(widget.categoria['budget_monthly'])
            .toStringAsFixed(2)
            .replaceAll('.', ',')
        : '',
  );
  late String _icona = widget.categoria['icon']?.toString() ??
      CategoryIcons.selectable.first.key;
  late String _colore =
      (widget.categoria['color']?.toString() ?? Fmt.hex(AppColors.primary))
          .toUpperCase();
  bool _salvataggio = false;
  String? _errore;

  static double _num(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  bool get _spesa =>
      (widget.categoria['category_type'] ?? 'expense') == 'expense';

  @override
  void dispose() {
    _nome.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _salva() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() => _errore = 'Dai un nome alla categoria.');
      return;
    }
    setState(() {
      _salvataggio = true;
      _errore = null;
    });
    try {
      await ref.read(apiClientProvider).updateCategory(
        widget.categoria['id'].toString(),
        {
          'name': nome,
          'icon': _icona,
          'color': _colore,
          if (_spesa) 'budget_monthly': Fmt.parseAmount(_budget.text) ?? 0,
        },
      );
      ref.invalidate(categoriesProvider);
      ref.invalidate(spendingReportProvider);
      ref.invalidate(dashboardDataProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _salvataggio = false;
          _errore = savyErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final tinta = Fmt.hexColor(_colore, fallback: AppColors.primary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Modifica categoria'),
        Row(
          children: [
            SavyIconTile(
              icon: CategoryIcons.of(_icona),
              color: tinta,
              size: 48,
              radius: 16,
              iconSize: 24,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _nome,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() => _errore = null),
                decoration: const InputDecoration(hintText: 'Nome'),
              ),
            ),
          ],
        ),
        const SavySectionLabel('Icona',
            padding: EdgeInsets.fromLTRB(0, 18, 0, 10)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in CategoryIcons.selectable)
              Tooltip(
                message: o.label,
                child: Material(
                  color: o.key == _icona ? tinta : p.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: o.key == _icona ? tinta : p.stroke,
                      width: o.key == _icona ? 2 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setState(() => _icona = o.key),
                    child: SizedBox(
                      width: 46,
                      height: 46,
                      child: Icon(
                        o.icon,
                        size: 21,
                        color: o.key == _icona ? Colors.white : p.ink2,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SavySectionLabel('Colore',
            padding: EdgeInsets.fromLTRB(0, 18, 0, 10)),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in AppColors.categoryColors)
              Builder(builder: (context) {
                final hex = Fmt.hex(c);
                final usato =
                    widget.coloriUsati.contains(hex) && hex != _colore;
                return GestureDetector(
                  onTap: usato ? null : () => setState(() => _colore = hex),
                  child: Opacity(
                    opacity: usato ? 0.35 : 1,
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: hex == _colore ? p.ink : p.stroke,
                          width: hex == _colore ? 3 : 1,
                        ),
                      ),
                      child: usato
                          ? const Icon(Icons.close_rounded,
                              size: 14, color: Colors.white)
                          : null,
                    ),
                  ),
                );
              }),
          ],
        ),
        if (_spesa) ...[
          const SavySectionLabel('Budget mensile · opzionale',
              padding: EdgeInsets.fromLTRB(0, 18, 0, 10)),
          TextField(
            controller: _budget,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                hintText: 'Nessun limite', suffixText: '€'),
          ),
        ],
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
        ],
        const SizedBox(height: 20),
        SavyPrimaryButton(
          label: 'Salva modifiche',
          loading: _salvataggio,
          onPressed: _salva,
        ),
      ],
    );
  }
}
