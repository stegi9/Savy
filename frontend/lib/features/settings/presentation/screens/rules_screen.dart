import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';

/// Le regole dell'utente, dal server.
final rulesProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  return ref.read(apiClientProvider).getRules();
});

/// Regole di categorizzazione: «se l'esercente contiene X, categoria Y».
///
/// Ne nasce una a ogni correzione manuale, e si possono scrivere a mano.
/// Valgono prima dell'AI: sono il modo per rendere prevedibile la
/// classificazione dei negozi che si frequentano davvero.
class RulesScreen extends ConsumerWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final regole = ref.watch(rulesProvider);

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(rulesProvider),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              kSavyGutter,
              MediaQuery.paddingOf(context).top,
              kSavyGutter,
              savyBottomSpace(context),
            ),
            children: [
              SavyTopBar(
                title: 'Regole',
                fallbackRoute: '/settings',
                action: SavyPillButton(
                  label: '+ Nuova',
                  onTap: () => _nuova(context, ref),
                ),
              ),
              Text(
                'Quando l\'esercente di un movimento contiene il testo di una '
                'regola, la categoria è assegnata subito, senza passare '
                'dall\'AI. Ogni volta che correggi una categoria a mano, Savy '
                'ne crea una per te.',
                style: TextStyle(fontSize: 13.5, height: 1.45, color: p.ink2),
              ),
              const SizedBox(height: 16),
              ...regole.when(
                loading: () => const [SavyLoading()],
                error: (_, __) => [
                  SavyErrorState(onRetry: () => ref.invalidate(rulesProvider)),
                ],
                data: (elenco) => elenco.isEmpty
                    ? [
                        SavyEmptyState(
                          icon: Icons.rule_rounded,
                          title: 'Nessuna regola',
                          message: 'Creane una, oppure correggi la categoria '
                              'di un movimento: comparirà qui.',
                          action: SavyPrimaryButton(
                            label: 'Nuova regola',
                            onPressed: () => _nuova(context, ref),
                          ),
                        ),
                      ]
                    : [
                        SavyCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < elenco.length; i++) ...[
                                if (i > 0) Divider(height: 1, color: p.stroke),
                                _RigaRegola(
                                  regola: elenco[i],
                                  onElimina: () =>
                                      _elimina(context, ref, elenco[i]),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _nuova(BuildContext context, WidgetRef ref) async {
    final creata = await showSavySheet<bool>(
      context,
      builder: (_) => const _ModuloRegola(),
    );
    if (creata == true) {
      ref.invalidate(rulesProvider);
      if (context.mounted) savySnack(context, 'Regola salvata');
    }
  }

  Future<void> _elimina(
      BuildContext context, WidgetRef ref, Map<String, dynamic> r) async {
    final conferma = await savyConfirm(
      context,
      title: 'Eliminare la regola?',
      message: 'I movimenti già categorizzati non cambiano. I prossimi con '
          '«${r['merchant_pattern']}» torneranno alla categorizzazione '
          'automatica.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!conferma) return;
    try {
      await ref.read(apiClientProvider).deleteRule(r['id'].toString());
      ref.invalidate(rulesProvider);
    } catch (e) {
      if (context.mounted) savySnack(context, savyErrorMessage(e), error: true);
    }
  }
}

class _RigaRegola extends StatelessWidget {
  final Map<String, dynamic> regola;
  final VoidCallback onElimina;

  const _RigaRegola({required this.regola, required this.onElimina});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final colore = Fmt.hexColor(regola['category_color'] as String?,
        fallback: AppColors.primary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Row(
        children: [
          SavyIconTile(
            icon: CategoryIcons.of(regola['category_icon'] as String?),
            color: colore,
            size: 38,
            radius: 12,
            iconSize: 19,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '«${regola['merchant_pattern']}»',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                Text(
                  '→ ${regola['category_name'] ?? 'categoria eliminata'}',
                  style: TextStyle(fontSize: 12.5, color: p.ink3),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Elimina',
            onPressed: onElimina,
            icon: Icon(Icons.delete_outline_rounded, color: p.ink3),
          ),
        ],
      ),
    );
  }
}

class _ModuloRegola extends ConsumerStatefulWidget {
  const _ModuloRegola();

  @override
  ConsumerState<_ModuloRegola> createState() => _ModuloRegolaState();
}

class _ModuloRegolaState extends ConsumerState<_ModuloRegola> {
  final _testo = TextEditingController();
  String? _categoria;
  bool _salvataggio = false;
  String? _errore;

  @override
  void dispose() {
    _testo.dispose();
    super.dispose();
  }

  Future<void> _salva() async {
    final testo = _testo.text.trim();
    if (testo.length < 2) {
      setState(() => _errore = 'Scrivi almeno due caratteri da riconoscere.');
      return;
    }
    if (_categoria == null) {
      setState(() => _errore = 'Scegli la categoria da assegnare.');
      return;
    }
    setState(() {
      _salvataggio = true;
      _errore = null;
    });
    try {
      await ref.read(apiClientProvider).createRule(
            merchantPattern: testo,
            categoryId: _categoria!,
          );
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
    final categorie = (ref.watch(categoriesProvider).valueOrNull ?? const [])
        .whereType<Map>()
        .map((c) => c.cast<String, dynamic>())
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Nuova regola'),
        const SavyFieldLabel('Se l\'esercente contiene'),
        TextField(
          controller: _testo,
          autofocus: true,
          textCapitalization: TextCapitalization.none,
          onChanged: (_) => setState(() => _errore = null),
          decoration: const InputDecoration(hintText: 'Es. esselunga'),
        ),
        const SizedBox(height: 6),
        Text(
          'Maiuscole e minuscole non contano.',
          style: TextStyle(fontSize: 12, color: p.ink3),
        ),
        const SizedBox(height: 16),
        const SavyFieldLabel('Assegna la categoria'),
        if (categorie.isEmpty)
          Text('Prima crea una categoria.',
              style: TextStyle(fontSize: 14, color: p.ink2))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in categorie)
                SavyChoiceChip(
                  label: c['name']?.toString() ?? '',
                  swatch: Fmt.hexColor(c['color'] as String?,
                      fallback: AppColors.primary),
                  selected: _categoria == c['id'],
                  onTap: () => setState(() {
                    _categoria = c['id'].toString();
                    _errore = null;
                  }),
                ),
            ],
          ),
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
        ],
        const SizedBox(height: 20),
        SavyPrimaryButton(
          label: 'Salva regola',
          loading: _salvataggio,
          onPressed: _salva,
        ),
      ],
    );
  }
}
