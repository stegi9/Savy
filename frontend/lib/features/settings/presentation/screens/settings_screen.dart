import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/providers/ai_provider.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/preferences_provider.dart';
import '../../../../core/l10n/app_strings.dart';
import '../../../../core/services/biometric_auth_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _nameController = TextEditingController();
  final _balanceController = TextEditingController();
  final _budgetController = TextEditingController();
  bool _budgetNotifications = true;
  bool _aiTips = true;
  bool _optimizationAlerts = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _budgetController.dispose();
    super.dispose();
  }

  Future<bool> _checkBiometricAvailability() async {
    try {
      final bioAuth = BiometricAuthService();
      return await bioAuth.isAvailable();
    } catch (e) {
      return false;
    }
  }

  Future<void> _enableBiometric() async {
    final bioAuth = BiometricAuthService();
    final authenticated = await bioAuth.authenticate(
      reason: 'Abilita autenticazione biometrica per Savy',
    );

    if (authenticated) {
      // TODO: Save preference
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Autenticazione biometrica abilitata'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    }
  }

  Future<void> _disableBiometric() async {
    // TODO: Remove preference
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Autenticazione biometrica disabilitata'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(userSettingsProvider);
    final prefsNotifier = ref.read(preferencesProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(AppStrings.get('settingsTitle')),
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
      ),
      body: settingsAsync.when(
        data: (settings) {
          if (_nameController.text.isEmpty) {
            _nameController.text = settings['full_name'] ?? '';
            final balance = settings['current_balance'];
            _balanceController.text = (balance is num)
                ? balance.toString()
                : (balance as String?) ?? '0';
            final budget = settings['monthly_budget'];
            _budgetController.text = (budget is num)
                ? budget.toString()
                : (budget as String?) ?? '0';
            _budgetNotifications = settings['budget_notifications'] ?? true;
            _aiTips = settings['ai_tips_enabled'] ?? true;
            _optimizationAlerts = settings['optimization_alerts'] ?? true;
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SettingsSection(
                  title: AppStrings.get('profileSection'),
                  icon: Icons.person_outline,
                  children: [
                    _SettingsTextField(
                      controller: _nameController,
                      label: AppStrings.get('nameLabel'),
                      icon: Icons.badge_outlined,
                    ),
                    const SizedBox(height: 16),
                    _SettingsTextField(
                      controller: _balanceController,
                      label: AppStrings.get('balanceLabel'),
                      icon: Icons.account_balance_wallet_outlined,
                      keyboardType: TextInputType.number,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _SettingsSection(
                  title: 'Conti',
                  icon: Icons.account_balance_outlined,
                  children: [
                    Consumer(
                      builder: (context, ref, _) {
                        final conti = ref.watch(activeAccountsProvider);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Gestisci i conti',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          subtitle: Text(
                            conti.length <= 1
                                ? 'Aggiungi carte, contanti o altri conti per tenerli separati.'
                                : '${conti.length} conti attivi',
                            style: TextStyle(
                              color:
                                  colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(Icons.account_balance_outlined,
                                color: colorScheme.primary),
                          ),
                          trailing: Icon(Icons.chevron_right,
                              color: colorScheme.onSurface),
                          onTap: () => context.push('/accounts'),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _SettingsSection(
                  title: 'Intelligenza artificiale',
                  icon: Icons.auto_awesome_outlined,
                  children: [
                    Consumer(
                      builder: (context, ref, _) {
                        final configured = ref.watch(aiConfiguredProvider);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            configured
                                ? 'Chiave configurata'
                                : 'Aggiungi la tua chiave',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          subtitle: Text(
                            configured
                                ? 'Il coach e la categorizzazione automatica sono attivi.'
                                : 'Senza chiave Savy funziona lo stesso, con le regole sui nomi dei negozi.',
                            style: TextStyle(
                              color:
                                  colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: (configured
                                      ? AppColors.successText
                                      : colorScheme.primary)
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              configured
                                  ? Icons.check_circle_outline
                                  : Icons.key_outlined,
                              color: configured
                                  ? AppColors.successText
                                  : colorScheme.primary,
                            ),
                          ),
                          trailing: Icon(Icons.chevron_right,
                              color: colorScheme.onSurface),
                          onTap: () => context.push('/settings/ai'),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _SettingsSection(
                  title: AppStrings.get('budgetSection'),
                  icon: Icons.savings_outlined,
                  children: [
                    _SettingsTextField(
                      controller: _budgetController,
                      label: AppStrings.get('budgetLabel'),
                      icon: Icons.euro,
                      keyboardType: TextInputType.number,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _SettingsSection(
                  title: AppStrings.get('notificationsSection'),
                  icon: Icons.notifications_outlined,
                  children: [
                    _SettingsSwitch(
                      title: AppStrings.get('budgetAlertTitle'),
                      subtitle: AppStrings.get('budgetAlertSubtitle'),
                      value: _budgetNotifications,
                      onChanged: (value) =>
                          setState(() => _budgetNotifications = value),
                    ),
                    _SettingsSwitch(
                      title: AppStrings.get('aiTipsTitle'),
                      subtitle: AppStrings.get('aiTipsSubtitle'),
                      value: _aiTips,
                      onChanged: (value) => setState(() => _aiTips = value),
                    ),
                    _SettingsSwitch(
                      title: AppStrings.get('optAlertTitle'),
                      subtitle: AppStrings.get('optAlertSubtitle'),
                      value: _optimizationAlerts,
                      onChanged: (value) =>
                          setState(() => _optimizationAlerts = value),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _SettingsSection(
                  title: AppStrings.get('appearanceSection'),
                  icon: Icons.palette_outlined,
                  children: [
                    _SettingsSwitch(
                      title: AppStrings.get('darkModeTitle'),
                      subtitle: AppStrings.get('darkModeSubtitle'),
                      value: prefsNotifier.isDarkMode,
                      onChanged: (value) => prefsNotifier.toggleTheme(value),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0, left: 4),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline,
                              size: 16, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            AppStrings.get('settingsApplyImmediately'),
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.primary,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _SettingsSection(
                  title: 'Sicurezza',
                  icon: Icons.security_outlined,
                  children: [
                    FutureBuilder<bool>(
                      future: _checkBiometricAvailability(),
                      builder: (context, snapshot) {
                        final isAvailable = snapshot.data ?? false;
                        return _SettingsSwitch(
                          title: 'Autenticazione Biometrica',
                          subtitle: isAvailable
                              ? 'Usa Face ID / Fingerprint per accedere'
                              : 'Non disponibile su questo dispositivo',
                          value: false, // TODO: Load from preferences
                          onChanged: (value) {
                            if (!isAvailable) {
                              return; // Early return if not available
                            }
                            if (value) {
                              _enableBiometric();
                            } else {
                              _disableBiometric();
                            }
                          },
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _SettingsSection(
                  title: AppStrings.get('languageSection'),
                  icon: Icons.language,
                  children: [
                    _SettingsSwitch(
                      title: AppStrings.get('languageTitle'),
                      subtitle: AppStrings.get('languageSubtitle'),
                      value: !prefsNotifier.isItalian,
                      onChanged: (value) =>
                          prefsNotifier.setLocale(value ? 'en' : 'it'),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                _SaveButton(
                  isLoading: _isLoading,
                  onPressed: _saveSettings,
                ),
                const SizedBox(height: 24),
                _PulsanteEsci(onEsci: _esci),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => Center(child: Text('Errore: $e')),
      ),
    );
  }

  /// Esce dall'account.
  ///
  /// Chiede conferma perché con la chiave AI salvata solo sul dispositivo
  /// uscire significa doverla reinserire: è una conseguenza che non si
  /// intuisce, e va detta prima e non dopo.
  Future<void> _esci() async {
    final aiConfigurata = ref.read(aiConfiguredProvider);

    final conferma = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Uscire da Savy?'),
        content: Text(
          aiConfigurata
              ? 'I tuoi dati restano al sicuro sul server e li ritrovi al '
                  'prossimo accesso. La chiave AI però è salvata solo su '
                  'questo dispositivo: dovrai reinserirla.'
              : 'I tuoi dati restano al sicuro sul server e li ritrovi al '
                  'prossimo accesso.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.errorText),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Esci'),
          ),
        ],
      ),
    );
    if (conferma != true) return;

    await ref.read(authStateProvider.notifier).logout();

    // I dati in memoria appartengono all'utente che sta uscendo: senza
    // svuotarli, chi accede subito dopo vedrebbe per un istante i conti e
    // le spese del precedente.
    ref.invalidate(dashboardDataProvider);
    ref.invalidate(transactionsProvider);
    ref.invalidate(categoriesProvider);
    ref.invalidate(accountsProvider);
    ref.read(selectedAccountProvider.notifier).state = null;

    if (mounted) context.go('/login');
  }

  Future<void> _saveSettings() async {
    setState(() => _isLoading = true);

    try {
      final apiClient = ref.read(apiClientProvider);
      await apiClient.updateUserSettings({
        'full_name': _nameController.text,
        'current_balance': double.tryParse(_balanceController.text) ?? 0.0,
        'monthly_budget': double.tryParse(_budgetController.text) ?? 0.0,
        'budget_notifications': _budgetNotifications,
        'ai_tips_enabled': _aiTips,
        'optimization_alerts': _optimizationAlerts,
      });

      ref.invalidate(userSettingsProvider);
      ref.invalidate(dashboardDataProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 12),
                Text('Impostazioni salvate con successo'),
              ],
            ),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            margin: const EdgeInsets.all(16),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Errore: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}

class _SettingsSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: theme.colorScheme.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }
}

class _SettingsTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType? keyboardType;

  const _SettingsTextField({
    required this.controller,
    required this.label,
    required this.icon,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return TextField(
      controller: controller,
      style: TextStyle(color: theme.colorScheme.onSurface),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.7)),
        prefixIcon: Icon(icon, color: theme.colorScheme.primary),
        filled: true,
        fillColor:
            isDark ? theme.scaffoldBackgroundColor : AppColors.background,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: theme.colorScheme.primary, width: 2),
        ),
      ),
      keyboardType: keyboardType,
    );
  }
}

class _SettingsSwitch extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitch({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? theme.scaffoldBackgroundColor : AppColors.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: theme.colorScheme.primary,
          ),
        ],
      ),
    );
  }
}

class _SaveButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onPressed;

  const _SaveButton({
    required this.isLoading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      height: 56,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [theme.colorScheme.primary, AppColors.primaryDark],
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withValues(alpha: 0.4),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: isLoading
            ? const SizedBox(
                height: 24,
                width: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.save_outlined, color: Colors.white),
                  const SizedBox(width: 12),
                  Text(
                    AppStrings.get('save'),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Pulsante di uscita, in fondo alle impostazioni.
///
/// Volutamente discreto e distante dal pulsante di salvataggio: è
/// un'azione che si cerca di rado e che non si vuole premere per sbaglio.
class _PulsanteEsci extends StatelessWidget {
  final VoidCallback onEsci;

  const _PulsanteEsci({required this.onEsci});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onEsci,
        icon: const Icon(Icons.logout, size: 18),
        label: const Text("Esci dall'account"),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.errorText,
          side: BorderSide(color: AppColors.errorText.withValues(alpha: 0.4)),
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
