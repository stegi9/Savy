import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/providers/ai_provider.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/bank_provider.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/providers/preferences_provider.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../../../core/providers/app_lock_provider.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/widgets/app_update_gate.dart';
import '../../../../core/services/biometric_auth_service.dart';
import '../widgets/my_data_sheet.dart';
import '../widgets/sessions_sheet.dart';
import '../widgets/set_pin_sheet.dart';

/// Impostazioni: ogni sezione mostra già il suo stato attuale.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// Valori delle notifiche appena cambiati, in attesa che il server li
  /// confermi: l'interruttore risponde subito invece di aspettare la rete.
  final Map<String, bool> _notifiche = {};

  bool _cercaAggiornamenti = false;

  double _num(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final impostazioni =
        ref.watch(userSettingsProvider).valueOrNull ?? const {};
    final profilo =
        (ref.watch(dashboardDataProvider).valueOrNull?['profile'] as Map?) ??
            const {};
    final conti = ref.watch(activeAccountsProvider);
    final categorie = ref.watch(categoriesProvider).valueOrNull;
    final bollette = ref.watch(billsProvider).valueOrNull;
    final aiConfigurata = ref.watch(aiConfiguredProvider);
    final preferenze = ref.watch(preferencesProvider);

    final nome = (impostazioni['full_name'] ?? profilo['full_name'] ?? '')
        .toString()
        .trim();
    final email = profilo['email']?.toString() ?? '';
    final budget = _num(impostazioni['monthly_budget']);
    final conBudget = categorie
        ?.whereType<Map>()
        .where((c) => _num(c['budget_monthly']) > 0)
        .length;

    bool notifica(String chiave) =>
        _notifiche[chiave] ?? (impostazioni[chiave] as bool? ?? true);

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            kSavyGutter,
            MediaQuery.paddingOf(context).top,
            kSavyGutter,
            savyBottomSpace(context),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 26, 0, 16),
              child: Text(
                AppStrings.get('settingsTitle'),
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                  color: p.ink,
                ),
              ),
            ),
            SavyCard(
              radius: 22,
              padding: const EdgeInsets.all(16),
              onTap: () => _modificaProfilo(nome, budget),
              child: Row(
                children: [
                  SavyAvatar(name: nome, size: 52),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nome.isEmpty ? 'Il tuo profilo' : nome,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                        Text(
                          email.isEmpty ? 'Nome e budget mensile' : email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: p.ink3),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: p.ink3),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _Sezione(
              icona: Icons.account_balance_outlined,
              colore: const Color(0xFF176DA7),
              titolo: 'Conti',
              dettaglio: conti.isEmpty
                  ? 'Carte, contanti e conti separati'
                  : '${conti.length} ${conti.length == 1 ? 'attivo' : 'attivi'}'
                      ' · ${conti.take(3).map((c) => c.name).join(', ')}',
              onTap: () => context.push('/accounts'),
            ),
            _Sezione(
              icona: Icons.grid_view_rounded,
              colore: const Color(0xFFC719C8),
              titolo: 'Categorie',
              dettaglio: categorie == null
                  ? 'Spese ed entrate, con budget'
                  : '${categorie.length} categorie · $conBudget con budget mensile',
              onTap: () => context.push('/categories'),
            ),
            _Sezione(
              icona: Icons.auto_awesome_outlined,
              colore: const Color(0xFF5556FD),
              titolo: 'Intelligenza artificiale',
              dettaglio: aiConfigurata
                  ? 'Chiave configurata · coach attivo'
                  : 'Aggiungi la tua chiave per il coach',
              onTap: () => context.push('/settings/ai'),
            ),
            _Sezione(
              icona: Icons.account_balance_rounded,
              colore: const Color(0xFF0B3D91),
              titolo: 'Collegamento banca',
              dettaglio: ref.watch(bankConfiguredProvider)
                  ? 'Movimenti scaricati dalla banca'
                  : 'I movimenti arrivano da soli, senza file',
              onTap: () => context.push('/settings/bank'),
            ),
            _Sezione(
              icona: Icons.trending_up_rounded,
              colore: const Color(0xFF068559),
              titolo: 'Budget',
              dettaglio: budget > 0
                  ? '${Fmt.euro(budget, round: true)} al mese'
                  : 'Nessun budget mensile impostato',
              onTap: () => _modificaProfilo(nome, budget),
            ),
            _Sezione(
              icona: Icons.receipt_long_outlined,
              colore: const Color(0xFFAA5F04),
              titolo: 'Bollette',
              dettaglio: bollette == null
                  ? 'Scadenze ricorrenti'
                  : '${bollette.length} ${bollette.length == 1 ? 'ricorrenza' : 'ricorrenze'}',
              onTap: () => context.push('/bills'),
            ),
            _Sezione(
              icona: Icons.rule_rounded,
              colore: const Color(0xFF8D0677),
              titolo: 'Regole di categorizzazione',
              dettaglio: 'Assegna la categoria dal nome dell\'esercente',
              onTap: () => context.push('/settings/rules'),
            ),
            _Sezione(
              icona: Icons.flag_outlined,
              colore: AppColors.primary,
              titolo: 'Guida ai primi passi',
              dettaglio: 'AI, banca, file, categorie, trasferimenti e report',
              onTap: () => context.push('/benvenuto'),
            ),
            _Sezione(
              icona: Icons.language_rounded,
              colore: const Color(0xFF08B7C3),
              titolo: AppStrings.get('languageSection'),
              dettaglio: preferenze.locale.languageCode == 'it'
                  ? 'Italiano · valuta euro (€)'
                  : 'English · euro (€)',
              onTap: _scegliLingua,
            ),
            _Sezione(
              icona: Icons.folder_shared_outlined,
              colore: const Color(0xFF8E9F0F),
              titolo: 'I tuoi dati',
              dettaglio: 'Esporta tutto, o elimina l\'account',
              onTap: () => showSavySheet<void>(
                context,
                builder: (_) => const MyDataSheet(),
              ),
            ),
            const SizedBox(height: 8),
            SavyCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      const SavyIconTile(
                        icon: Icons.contrast_rounded,
                        color: Color(0xFF5556FD),
                        size: 40,
                        radius: 13,
                        iconSize: 20,
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Aspetto',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: p.ink,
                              ),
                            ),
                            Text(
                              switch (preferenze.themeMode) {
                                ThemeMode.system =>
                                  'Automatico · segue il sistema',
                                ThemeMode.dark => 'Tema scuro sempre attivo',
                                ThemeMode.light => 'Tema chiaro sempre attivo',
                              },
                              style: TextStyle(fontSize: 12.5, color: p.ink3),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SavySegmented<ThemeMode>(
                    value: preferenze.themeMode,
                    segments: const [
                      SavySegment(ThemeMode.light, 'Chiaro'),
                      SavySegment(ThemeMode.dark, 'Scuro'),
                      SavySegment(ThemeMode.system, 'Auto'),
                    ],
                    onChanged: (m) =>
                        ref.read(preferencesProvider.notifier).setThemeMode(m),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SavyCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _Interruttore(
                    titolo: AppStrings.get('budgetAlertTitle'),
                    dettaglio: AppStrings.get('budgetAlertSubtitle'),
                    valore: notifica('budget_notifications'),
                    onChanged: (v) => _aggiorna('budget_notifications', v),
                  ),
                  Divider(height: 1, color: p.stroke),
                  _Interruttore(
                    titolo: AppStrings.get('aiTipsTitle'),
                    dettaglio: AppStrings.get('aiTipsSubtitle'),
                    valore: notifica('ai_tips_enabled'),
                    onChanged: (v) => _aggiorna('ai_tips_enabled', v),
                  ),
                  Divider(height: 1, color: p.stroke),
                  _Interruttore(
                    titolo: AppStrings.get('optAlertTitle'),
                    dettaglio: AppStrings.get('optAlertSubtitle'),
                    valore: notifica('optimization_alerts'),
                    onChanged: (v) => _aggiorna('optimization_alerts', v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const _SezioneSicurezza(),
            const SizedBox(height: 22),
            // Volutamente discreto: è un'azione che si cerca di rado e che
            // non si vuole premere per sbaglio.
            Center(
              child: TextButton(
                onPressed: _esci,
                style: TextButton.styleFrom(foregroundColor: p.ink3),
                child: const Text("Esci dall'account"),
              ),
            ),
            FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (context, snap) => Text(
                snap.hasData
                    ? 'Savy ${snap.data!.version} · build ${snap.data!.buildNumber}'
                    : 'Savy',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: p.ink3),
              ),
            ),
            if (AppUpdateService.supported)
              Center(
                child: SavyLink(
                  label: _cercaAggiornamenti
                      ? 'Controllo…'
                      : 'Cerca aggiornamenti',
                  color: p.ink3,
                  fontSize: 12.5,
                  onTap: _cercaAggiornamenti ? null : _controllaAggiornamenti,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Controllo manuale della versione: l'automatico c'è, ma quando si
  /// aspetta un aggiornamento appena pubblicato serve poterlo chiedere.
  Future<void> _controllaAggiornamenti() async {
    setState(() => _cercaAggiornamenti = true);
    final servizio = AppUpdateService();
    final aggiornamento = await servizio.check();
    if (!mounted) return;
    setState(() => _cercaAggiornamenti = false);

    if (aggiornamento == null) {
      savySnack(context, 'Savy è già aggiornata');
      return;
    }
    await mostraAggiornamento(context, aggiornamento, servizio);
  }

  Future<void> _aggiorna(String chiave, bool valore) async {
    setState(() => _notifiche[chiave] = valore);
    try {
      await ref.read(apiClientProvider).updateUserSettings({chiave: valore});
      ref.invalidate(userSettingsProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() => _notifiche[chiave] = !valore);
      savySnack(context, 'Non sono riuscito a salvare la preferenza.',
          error: true);
    }
  }

  Future<void> _modificaProfilo(String nome, double budget) async {
    final salvato = await showSavySheet<bool>(
      context,
      builder: (_) => _ModuloProfilo(nome: nome, budget: budget),
    );
    if (salvato == true && mounted) savySnack(context, 'Impostazioni salvate');
  }

  Future<void> _scegliLingua() async {
    final attuale = ref.read(preferencesProvider).locale.languageCode;
    final scelta = await showSavySheet<String>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SavySheetHeader(title: AppStrings.get('languageSection')),
          for (final (codice, nome) in const [
            ('it', 'Italiano'),
            ('en', 'English'),
          ])
            SavySheetAction(
              icon: codice == attuale
                  ? Icons.check_circle_rounded
                  : Icons.circle_outlined,
              label: nome,
              onTap: () => Navigator.pop(sheetContext, codice),
            ),
        ],
      ),
    );
    if (scelta != null) {
      await ref.read(preferencesProvider.notifier).setLocale(scelta);
    }
  }

  /// Esce dall'account.
  ///
  /// Chiede conferma perché con la chiave AI salvata solo sul dispositivo
  /// uscire significa doverla reinserire: è una conseguenza che non si
  /// intuisce, e va detta prima e non dopo.
  Future<void> _esci() async {
    final aiConfigurata = ref.read(aiConfiguredProvider);

    final conferma = await savyConfirm(
      context,
      title: 'Uscire da Savy?',
      message: aiConfigurata
          ? 'I tuoi dati restano al sicuro sul server e li ritrovi al '
              'prossimo accesso. La chiave AI però è salvata solo su '
              'questo dispositivo: dovrai reinserirla.'
          : 'I tuoi dati restano al sicuro sul server e li ritrovi al '
              'prossimo accesso.',
      confirmLabel: 'Esci',
      destructive: true,
    );
    if (!conferma) return;

    // Prima si chiude la sessione sul server, finché il token c'è ancora.
    await ref.read(apiClientProvider).logout();
    await ref.read(authStateProvider.notifier).logout();

    // I dati in memoria appartengono all'utente che sta uscendo: senza
    // svuotarli, chi accede subito dopo vedrebbe per un istante i conti e
    // le spese del precedente.
    ref.invalidate(dashboardDataProvider);
    ref.invalidate(transactionsProvider);
    ref.invalidate(categoriesProvider);
    ref.invalidate(billsProvider);
    ref.invalidate(userSettingsProvider);
    ref.invalidate(spendingReportProvider);
    ref.invalidate(accountsProvider);
    ref.read(selectedAccountProvider.notifier).state = null;

    if (mounted) context.go('/login');
  }
}

class _Sezione extends StatelessWidget {
  final IconData icona;
  final Color colore;
  final String titolo;
  final String dettaglio;
  final VoidCallback onTap;

  const _Sezione({
    required this.icona,
    required this.colore,
    required this.titolo,
    required this.dettaglio,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SavyCard(
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          children: [
            SavyIconTile(
              icon: icona,
              color: colore,
              size: 40,
              radius: 13,
              iconSize: 20,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titolo,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                  Text(
                    dettaglio,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: p.ink3),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: p.ink3),
          ],
        ),
      ),
    );
  }
}

/// Blocco dell'app: PIN, e impronta o volto dove il telefono li offre.
class _SezioneSicurezza extends ConsumerStatefulWidget {
  const _SezioneSicurezza();

  @override
  ConsumerState<_SezioneSicurezza> createState() => _SezioneSicurezzaState();
}

class _SezioneSicurezzaState extends ConsumerState<_SezioneSicurezza> {
  late final Future<bool> _biometriaDisponibile =
      BiometricAuthService().isAvailable();

  Future<void> _attiva() async {
    final pin = await showSavySheet<String>(
      context,
      scrollable: false,
      builder: (_) => const SetPinSheet(),
    );
    if (pin == null || !mounted) return;
    await ref.read(appLockProvider.notifier).enable(pin);
    if (mounted) savySnack(context, 'Blocco attivato');
  }

  Future<void> _disattiva() async {
    final conferma = await savyConfirm(
      context,
      title: 'Togliere il blocco?',
      message: 'Chiunque apra il telefono potrà vedere i tuoi saldi.',
      confirmLabel: 'Togli',
    );
    if (conferma) await ref.read(appLockProvider.notifier).disable();
  }

  Future<void> _biometria(bool valore) async {
    if (valore) {
      // Si verifica subito che funzioni: attivarla alla cieca e scoprire
      // alla prossima apertura che il sensore non risponde sarebbe peggio.
      final ok = await BiometricAuthService()
          .authenticate(reason: 'Conferma per usare impronta o volto');
      if (!ok) return;
    }
    await ref.read(appLockProvider.notifier).setBiometric(valore);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final lock = ref.watch(appLockProvider);

    return SavyCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
            child: Row(
              children: [
                const SavyIconTile(
                  icon: Icons.lock_outline_rounded,
                  color: Color(0xFF176DA7),
                  size: 40,
                  radius: 13,
                  iconSize: 20,
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sicurezza',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                      Text(
                        lock.enabled
                            ? 'PIN richiesto all\'apertura'
                            : 'L\'app si apre senza chiedere niente',
                        style: TextStyle(fontSize: 12.5, color: p.ink3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _Interruttore(
            titolo: 'Blocca l\'app con un PIN',
            dettaglio: 'All\'apertura e dopo 30 secondi in secondo piano',
            valore: lock.enabled,
            onChanged: (v) => v ? _attiva() : _disattiva(),
          ),
          if (lock.enabled) ...[
            Divider(height: 1, color: p.stroke),
            FutureBuilder<bool>(
              future: _biometriaDisponibile,
              builder: (context, snap) {
                final disponibile = snap.data ?? false;
                return _Interruttore(
                  titolo: 'Impronta o volto',
                  dettaglio: disponibile
                      ? 'Sblocca senza digitare il PIN'
                      : 'Non disponibile su questo dispositivo',
                  valore: lock.biometric,
                  onChanged: disponibile ? _biometria : (_) {},
                );
              },
            ),
            Divider(height: 1, color: p.stroke),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SavyLink(label: 'Cambia PIN', onTap: _attiva),
              ),
            ),
          ],
          Divider(height: 1, color: p.stroke),
          InkWell(
            onTap: () => showSavySheet<void>(
              context,
              builder: (_) => const SessionsSheet(),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Dispositivi collegati',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                        Text(
                          'Vedi dove sei connesso e scollega un telefono perso',
                          style: TextStyle(fontSize: 12, color: p.ink3),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: p.ink3),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Interruttore extends StatelessWidget {
  final String titolo;
  final String dettaglio;
  final bool valore;
  final ValueChanged<bool> onChanged;

  const _Interruttore({
    required this.titolo,
    required this.dettaglio,
    required this.valore,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titolo,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                Text(dettaglio, style: TextStyle(fontSize: 12, color: p.ink3)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SavyToggle(value: valore, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _ModuloProfilo extends ConsumerStatefulWidget {
  final String nome;
  final double budget;

  const _ModuloProfilo({required this.nome, required this.budget});

  @override
  ConsumerState<_ModuloProfilo> createState() => _ModuloProfiloState();
}

class _ModuloProfiloState extends ConsumerState<_ModuloProfilo> {
  late final _nome = TextEditingController(text: widget.nome);
  late final _budget = TextEditingController(
    text: widget.budget > 0
        ? widget.budget.toStringAsFixed(2).replaceAll('.', ',')
        : '',
  );
  bool _salvataggio = false;
  String? _errore;

  @override
  void dispose() {
    _nome.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _salva() async {
    setState(() {
      _salvataggio = true;
      _errore = null;
    });
    try {
      await ref.read(apiClientProvider).updateUserSettings({
        'full_name': _nome.text.trim(),
        'monthly_budget': Fmt.parseAmount(_budget.text) ?? 0.0,
      });
      ref.invalidate(userSettingsProvider);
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Profilo e budget'),
        SavyFieldLabel(AppStrings.get('nameLabel')),
        TextField(
          controller: _nome,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Come ti chiami'),
        ),
        const SizedBox(height: 16),
        const SavyFieldLabel('Budget mensile'),
        TextField(
          controller: _budget,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '0,00', suffixText: '€'),
        ),
        const SizedBox(height: 6),
        Text(
          'Il tetto di spesa del mese, somma di tutte le categorie.',
          style: TextStyle(fontSize: 12, color: p.ink3),
        ),
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
        ],
        const SizedBox(height: 22),
        SavyPrimaryButton(
          label: AppStrings.get('save'),
          loading: _salvataggio,
          onPressed: _salva,
        ),
      ],
    );
  }
}
