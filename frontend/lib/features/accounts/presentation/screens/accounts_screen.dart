import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/models/account_model.dart';
import '../providers/accounts_provider.dart';

/// Gestione dei conti: elenco, creazione, modifica, archiviazione.
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conti = ref.watch(accountsProvider);
    final valuta = NumberFormat.currency(locale: 'it_IT', symbol: '€');

    return Scaffold(
      appBar: AppBar(
        title: const Text('I tuoi conti'),
        actions: [
          IconButton(
            tooltip: 'Conti archiviati',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => _mostraArchiviati(context, ref),
          ),
        ],
      ),
      body: conti.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _Errore(
            onRetry: () => ref.read(accountsProvider.notifier).refresh()),
        data: (dati) {
          final attivi = dati.accounts.where((c) => !c.isArchived).toList();
          return RefreshIndicator(
            onRefresh: () => ref.read(accountsProvider.notifier).refresh(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                _TotalePatrimonio(totale: dati.totalBalance, valuta: valuta),
                const SizedBox(height: 20),
                ...attivi.map(
                  (c) => _RigaConto(
                    conto: c,
                    valuta: valuta,
                    onModifica: () => _apriModulo(context, ref, conto: c),
                    onArchivia: () => _archivia(context, ref, c),
                    onElimina: () => _elimina(context, ref, c),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _apriModulo(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Nuovo conto'),
      ),
    );
  }

  Future<void> _apriModulo(BuildContext context, WidgetRef ref,
      {Account? conto}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ModuloConto(conto: conto),
    );
  }

  Future<void> _archivia(
      BuildContext context, WidgetRef ref, Account conto) async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Archiviare «${conto.name}»?'),
        content: const Text(
          'Il conto sparisce dall\'elenco e dal patrimonio totale, ma i suoi '
          'movimenti restano: i report sui mesi passati non cambiano. '
          'Puoi riaprirlo quando vuoi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Archivia'),
          ),
        ],
      ),
    );
    if (conferma != true) return;

    try {
      await ref.read(accountsProvider.notifier).archive(conto.id);
    } catch (e) {
      if (context.mounted) _avviso(context, _messaggio(e));
    }
  }

  Future<void> _elimina(
      BuildContext context, WidgetRef ref, Account conto) async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminare «${conto.name}»?'),
        content: const Text(
          'Il conto non ha movimenti, quindi si può eliminare del tutto. '
          'L\'operazione non si annulla.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.errorText),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (conferma != true) return;

    try {
      await ref.read(accountsProvider.notifier).delete(conto.id);
    } catch (e) {
      if (context.mounted) _avviso(context, _messaggio(e));
    }
  }

  Future<void> _mostraArchiviati(BuildContext context, WidgetRef ref) async {
    final dati = await ref.read(accountiArchiviatiProvider.future);
    final archiviati = dati.accounts.where((c) => c.isArchived).toList();
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: archiviati.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Nessun conto archiviato.',
                  textAlign: TextAlign.center,
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(
                    title: Text('Conti archiviati'),
                    subtitle: Text(
                      'Non compaiono nel totale, ma i loro movimenti restano '
                      'nei report dei periodi passati.',
                    ),
                  ),
                  const Divider(height: 1),
                  ...archiviati.map(
                    (c) => ListTile(
                      leading: Icon(c.displayIcon, color: c.displayColor),
                      title: Text(c.name),
                      subtitle: Text('${c.transactionCount} movimenti'),
                      trailing: TextButton(
                        onPressed: () async {
                          await ref
                              .read(accountsProvider.notifier)
                              .archive(c.id, archived: false);
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: const Text('Riapri'),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Elenco che comprende anche i conti chiusi.
///
/// Richiesta separata e a consumo: la lettura normale dei conti serve a ogni
/// schermata, mentre gli archiviati interessano solo a chi apre quel pannello.
final accountiArchiviatiProvider =
    FutureProvider.autoDispose<AccountsSummary>((ref) async {
  return ref.read(apiClientProvider).getAccounts(includeArchived: true);
});

void _avviso(BuildContext context, String messaggio) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(messaggio), backgroundColor: AppColors.errorText),
  );
}

/// Estrae il messaggio che il backend ha pensato per l'utente, invece di
/// mostrargli l'eccezione tecnica.
String _messaggio(Object errore) {
  final testo = errore.toString();
  final match = RegExp(r'"detail"\s*:\s*"([^"]+)"').firstMatch(testo);
  if (match != null) return match.group(1)!;
  return 'Operazione non riuscita. Riprova.';
}

class _TotalePatrimonio extends StatelessWidget {
  final double totale;
  final NumberFormat valuta;

  const _TotalePatrimonio({required this.totale, required this.valuta});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Totale sui conti attivi', style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(
            valuta.format(totale),
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: totale < 0 ? AppColors.errorText : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _RigaConto extends StatelessWidget {
  final Account conto;
  final NumberFormat valuta;
  final VoidCallback onModifica;
  final VoidCallback onArchivia;
  final VoidCallback onElimina;

  const _RigaConto({
    required this.conto,
    required this.valuta,
    required this.onModifica,
    required this.onArchivia,
    required this.onElimina,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.divider),
      ),
      child: ListTile(
        onTap: onModifica,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: conto.displayColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(conto.displayIcon, color: conto.displayColor),
        ),
        title: Text(conto.name, style: theme.textTheme.titleSmall),
        subtitle: Text(
          '${conto.typeLabel} · ${conto.transactionCount} movimenti',
          style: theme.textTheme.bodySmall,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              valuta.format(conto.currentBalance),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: conto.currentBalance < 0 ? AppColors.errorText : null,
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (scelta) {
                if (scelta == 'modifica') onModifica();
                if (scelta == 'archivia') onArchivia();
                if (scelta == 'elimina') onElimina();
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'modifica', child: Text('Modifica')),
                const PopupMenuItem(value: 'archivia', child: Text('Archivia')),
                PopupMenuItem(
                  value: 'elimina',
                  enabled: conto.canBeDeleted,
                  child: Text(
                    conto.canBeDeleted ? 'Elimina' : 'Elimina (ha movimenti)',
                    style: TextStyle(
                      color: conto.canBeDeleted ? AppColors.errorText : null,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Modulo di creazione e modifica.
class _ModuloConto extends ConsumerStatefulWidget {
  final Account? conto;
  const _ModuloConto({this.conto});

  @override
  ConsumerState<_ModuloConto> createState() => _ModuloContoState();
}

class _ModuloContoState extends ConsumerState<_ModuloConto> {
  late final TextEditingController _nome;
  late final TextEditingController _saldo;
  late String _tipo;
  bool _inCorso = false;
  String? _errore;

  bool get _modifica => widget.conto != null;

  @override
  void initState() {
    super.initState();
    _nome = TextEditingController(text: widget.conto?.name ?? '');
    _saldo = TextEditingController(
      text: widget.conto != null
          ? widget.conto!.initialBalance.toStringAsFixed(2)
          : '',
    );
    _tipo = widget.conto?.accountType ?? 'checking';
  }

  @override
  void dispose() {
    _nome.dispose();
    _saldo.dispose();
    super.dispose();
  }

  Future<void> _salva() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() => _errore = 'Dai un nome al conto.');
      return;
    }

    setState(() {
      _inCorso = true;
      _errore = null;
    });

    final saldo = double.tryParse(_saldo.text.replaceAll(',', '.')) ?? 0;

    try {
      final notifier = ref.read(accountsProvider.notifier);
      if (_modifica) {
        await notifier.modifica(
          widget.conto!.id,
          name: nome,
          accountType: _tipo,
          initialBalance: saldo,
        );
      } else {
        await notifier.create(
          name: nome,
          accountType: _tipo,
          initialBalance: saldo,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _inCorso = false;
          _errore = _messaggio(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        // Lascia spazio alla tastiera, altrimenti il pulsante finisce sotto.
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _modifica ? 'Modifica conto' : 'Nuovo conto',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _nome,
            autofocus: !_modifica,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nome',
              hintText: 'Intesa, Revolut, Contanti…',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _tipo,
            decoration: const InputDecoration(
              labelText: 'Tipo',
              border: OutlineInputBorder(),
            ),
            items: accountTypeLabels.entries
                .map(
                    (e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(growable: false),
            onChanged: (v) => setState(() => _tipo = v ?? 'checking'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _saldo,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^-?\d*[.,]?\d{0,2}')),
            ],
            decoration: const InputDecoration(
              labelText: 'Saldo attuale (€)',
              border: OutlineInputBorder(),
              helperText:
                  'Quanto c\'è adesso sul conto. I movimenti che registrerai '
                  'partiranno da qui.',
              helperMaxLines: 3,
            ),
          ),
          if (_errore != null) ...[
            const SizedBox(height: 14),
            Text(
              _errore!,
              style: const TextStyle(color: AppColors.errorText),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _inCorso ? null : _salva,
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: _inCorso
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_modifica ? 'Salva' : 'Crea conto'),
          ),
        ],
      ),
    );
  }
}

class _Errore extends StatelessWidget {
  final VoidCallback onRetry;
  const _Errore({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 40),
            const SizedBox(height: 12),
            const Text(
              'Non riesco a caricare i conti. Controlla la connessione.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Riprova')),
          ],
        ),
      ),
    );
  }
}
