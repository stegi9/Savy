import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';

/// Creazione di una categoria, con anteprima dal vivo.
class NewCategoryScreen extends ConsumerStatefulWidget {
  final String initialType;

  const NewCategoryScreen({super.key, this.initialType = 'expense'});

  @override
  ConsumerState<NewCategoryScreen> createState() => _NewCategoryScreenState();
}

class _NewCategoryScreenState extends ConsumerState<NewCategoryScreen> {
  final _nome = TextEditingController();
  final _budget = TextEditingController();
  late String _tipo =
      widget.initialType == 'income' ? 'income' : 'expense';
  String _icona = CategoryIcons.selectable.first.key;
  String? _colore;
  bool _salvataggio = false;
  String? _errore;

  @override
  void dispose() {
    _nome.dispose();
    _budget.dispose();
    super.dispose();
  }

  void _chiudi([bool creata = false]) {
    if (Navigator.of(context).canPop()) {
      context.pop(creata);
    } else {
      context.go('/categories');
    }
  }

  Future<void> _salva(String? colore) async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() => _errore = 'Dai un nome alla categoria.');
      return;
    }
    if (colore == null) {
      setState(() => _errore =
          'Tutte le tinte sono già usate: elimina una categoria che non usi.');
      return;
    }

    setState(() {
      _salvataggio = true;
      _errore = null;
    });

    try {
      await ref.read(apiClientProvider).createCategory(
            name: nome,
            icon: _icona,
            color: colore,
            categoryType: _tipo,
            budgetMonthly:
                _tipo == 'expense' ? (Fmt.parseAmount(_budget.text) ?? 0) : 0,
          );
      ref.invalidate(categoriesProvider);
      if (!mounted) return;
      savySnack(context, 'Categoria «$nome» creata');
      _chiudi(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _salvataggio = false;
          _errore = savyErrorMessage(
              e, 'Non sono riuscito a creare la categoria. Riprova.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final esistenti = (ref.watch(categoriesProvider).valueOrNull ?? const [])
        .whereType<Map>();
    final usate = <String, String>{
      for (final c in esistenti)
        if (c['color'] is String)
          (c['color'] as String).toUpperCase(): c['name']?.toString() ?? '',
    };
    final libere = AppColors.categoryColors
        .map(Fmt.hex)
        .where((h) => !usate.containsKey(h))
        .toList(growable: false);
    // Se la tinta scelta nel frattempo è stata presa, si passa alla prima
    // libera invece di tentare un salvataggio che verrebbe rifiutato.
    final colore = (_colore != null && libere.contains(_colore))
        ? _colore
        : (libere.isEmpty ? null : libere.first);
    final tinta = Fmt.hexColor(colore, fallback: p.ink3);
    final budget = Fmt.parseAmount(_budget.text) ?? 0;
    final nome = _nome.text.trim();
    final iconaScelta = CategoryIcons.of(_icona);

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            kSavyGutter,
            MediaQuery.paddingOf(context).top,
            kSavyGutter,
            MediaQuery.paddingOf(context).bottom + 40,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  SavyLink(
                    label: 'Annulla',
                    color: p.ink3,
                    fontSize: 14.5,
                    onTap: _chiudi,
                  ),
                  Expanded(
                    child: Text(
                      'Nuova categoria',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                  ),
                  SavyLink(
                    label: 'Salva',
                    fontSize: 14.5,
                    onTap: _salvataggio ? null : () => _salva(colore),
                  ),
                ],
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: tinta,
                borderRadius: BorderRadius.circular(26),
                boxShadow: p.cardShadow,
              ),
              child: Column(
                children: [
                  Container(
                    width: 74,
                    height: 74,
                    decoration: BoxDecoration(
                      color: const Color(0x38FFFFFF),
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Icon(iconaScelta, size: 34, color: Colors.white),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    nome.isEmpty ? 'Nome categoria' : nome,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _tipo == 'income'
                        ? 'Entrata'
                        : budget > 0
                            ? 'Spesa · budget ${Fmt.euro(budget)}/mese'
                            : 'Spesa · nessun budget',
                    style:
                        const TextStyle(fontSize: 13, color: Color(0xD9FFFFFF)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SavyCard(
              radius: 18,
              padding: const EdgeInsets.all(14),
              shadow: const [],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SavyFieldLabel('Nome'),
                  TextField(
                    controller: _nome,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() => _errore = null),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                    decoration: savyBareInput(context, hint: 'Es. Palestra'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SavySegmented<String>(
              value: _tipo,
              segments: [
                SavySegment('expense', 'Spesa', selectedColor: p.negative),
                SavySegment('income', 'Entrata', selectedColor: p.positive),
              ],
              onChanged: (v) => setState(() => _tipo = v),
            ),
            const SavySectionLabel('Icona',
                padding: EdgeInsets.fromLTRB(0, 22, 0, 10)),
            LayoutBuilder(
              builder: (context, vincoli) {
                final lato = (vincoli.maxWidth - 4 * 10) / 5;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final o in CategoryIcons.selectable)
                      Tooltip(
                        message: o.label,
                        child: SizedBox(
                          width: lato,
                          height: lato,
                          child: Material(
                            color: o.key == _icona ? tinta : p.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                              side: BorderSide(
                                color: o.key == _icona ? tinta : p.stroke,
                                width: o.key == _icona ? 2 : 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => setState(() => _icona = o.key),
                              child: Icon(
                                o.icon,
                                size: 23,
                                semanticLabel: o.label,
                                color:
                                    o.key == _icona ? Colors.white : p.ink2,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            SavySectionLabel(
              'Colore',
              padding: const EdgeInsets.fromLTRB(0, 22, 0, 10),
              trailing: Text(
                '${libere.length} tinte libere su ${AppColors.categoryColors.length}',
                style: TextStyle(fontSize: 12, color: p.ink3),
              ),
            ),
            LayoutBuilder(
              builder: (context, vincoli) {
                final lato = (vincoli.maxWidth - 5 * 12) / 6;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final c in AppColors.categoryColors)
                      _TintaColore(
                        colore: c,
                        lato: lato,
                        usataDa: usate[Fmt.hex(c)],
                        scelta: Fmt.hex(c) == colore,
                        onTap: () => setState(() => _colore = Fmt.hex(c)),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Le tinte sbarrate sono già usate da un\'altra categoria.',
              style: TextStyle(fontSize: 12, color: p.ink3),
            ),
            if (_tipo == 'expense') ...[
              const SavySectionLabel('Budget mensile · opzionale',
                  padding: EdgeInsets.fromLTRB(0, 22, 0, 10)),
              SavyCard(
                radius: 18,
                shadow: const [],
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _budget,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(fontSize: 17, color: p.ink),
                        decoration:
                            savyBareInput(context, hint: 'Nessun limite'),
                      ),
                    ),
                    Text('€', style: TextStyle(fontSize: 16, color: p.ink3)),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final v in const [50, 100, 200, 500]) ...[
                    if (v != 50) const SizedBox(width: 8),
                    Expanded(
                      child: Material(
                        color: p.chip,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: p.stroke),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => setState(() => _budget.text = '$v'),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: Text(
                              '$v €',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.ink2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            if (_errore != null) ...[
              const SizedBox(height: 14),
              Text(_errore!,
                  style: TextStyle(fontSize: 13, color: p.negative)),
            ],
            const SizedBox(height: 24),
            SavyPrimaryButton(
              label: 'Crea categoria',
              loading: _salvataggio,
              onPressed: () => _salva(colore),
            ),
            const SizedBox(height: 6),
            Center(
              child: SavyLink(
                label: 'Torna alle categorie',
                color: p.ink3,
                fontSize: 14,
                onTap: _chiudi,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TintaColore extends StatelessWidget {
  final Color colore;
  final double lato;
  final String? usataDa;
  final bool scelta;
  final VoidCallback onTap;

  const _TintaColore({
    required this.colore,
    required this.lato,
    required this.usataDa,
    required this.scelta,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final usata = usataDa != null;
    return Tooltip(
      message: usata ? 'Già usata da $usataDa' : 'Disponibile',
      child: GestureDetector(
        onTap: usata ? null : onTap,
        child: Opacity(
          opacity: usata ? 0.35 : 1,
          child: Container(
            width: lato,
            height: lato,
            decoration: BoxDecoration(
              color: colore,
              shape: BoxShape.circle,
              border: Border.all(
                color: scelta ? p.ink : p.stroke,
                width: scelta ? 3 : 1,
              ),
            ),
            child: usata
                ? const Icon(Icons.close_rounded, size: 16, color: Colors.white)
                : null,
          ),
        ),
      ),
    );
  }
}
