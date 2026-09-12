import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/providers/ai_provider.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/services/ai_settings_service.dart';
import '../../../../core/theme/app_colors.dart';

/// Configurazione dell'intelligenza artificiale.
///
/// L'app funziona senza: questa schermata serve a chi vuole i consigli del
/// coach e la categorizzazione automatica delle spese che le regole non
/// riconoscono. La chiave resta sul dispositivo.
class AiSettingsScreen extends ConsumerStatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  ConsumerState<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends ConsumerState<AiSettingsScreen> {
  final _keyController = TextEditingController();
  final _baseUrlController = TextEditingController();

  String? _providerId;
  String? _model;
  List<String> _availableModels = const [];

  bool _keyVisible = false;
  bool _testing = false;
  bool _loaded = false;
  String? _resultMessage;
  bool _resultOk = false;

  @override
  void initState() {
    super.initState();
    _restoreSavedSettings();
  }

  @override
  void dispose() {
    _keyController.dispose();
    _baseUrlController.dispose();
    super.dispose();
  }

  Future<void> _restoreSavedSettings() async {
    final settings = await ref.read(aiSettingsProvider.future);
    if (!mounted) return;
    setState(() {
      _providerId = settings.provider;
      _model = settings.model;
      _keyController.text = settings.apiKey ?? '';
      _baseUrlController.text = settings.baseUrl ?? '';
      _loaded = true;
    });
  }

  void _selectProvider(AiProvider provider) {
    setState(() {
      _providerId = provider.id;
      _model = provider.defaultModel;
      _availableModels = provider.suggestedModels;
      _resultMessage = null;
      if (provider.id != 'ollama') _baseUrlController.clear();
    });
  }

  /// Collauda la chiave e, se funziona, la salva.
  ///
  /// Il salvataggio avviene solo dopo un collaudo riuscito: una chiave
  /// sbagliata salvata in silenzio si manifesterebbe molto più tardi, come
  /// un errore incomprensibile durante una conversazione col coach.
  Future<void> _testAndSave() async {
    final providerId = _providerId;
    if (providerId == null) return;

    setState(() {
      _testing = true;
      _resultMessage = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final result = await api.validateAiKey(
        provider: providerId,
        apiKey: _keyController.text.trim(),
        model: _model,
        baseUrl: _baseUrlController.text.trim(),
      );

      final ok = result['valid'] == true;
      if (ok) {
        await ref.read(aiSettingsProvider.notifier).save(
              AiSettings(
                provider: providerId,
                apiKey: _keyController.text.trim(),
                model: _model,
                baseUrl: _baseUrlController.text.trim(),
              ),
            );
      }

      if (!mounted) return;
      setState(() {
        _resultOk = ok;
        _resultMessage = result['message'] as String?;
        final models = (result['available_models'] as List?)?.cast<String>();
        if (models != null && models.isNotEmpty) _availableModels = models;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resultOk = false;
        _resultMessage =
            'Non è stato possibile contattare il server di Savy. Controlla la connessione.';
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _removeKey() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rimuovere la chiave?'),
        content: const Text(
          'Savy continuerà a funzionare: le spese verranno categorizzate con '
          'le regole sui nomi dei negozi e il coach risponderà con i calcoli '
          'sul tuo saldo, senza commenti personalizzati.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rimuovi'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await ref.read(aiSettingsProvider.notifier).clear();
    if (!mounted) return;
    setState(() {
      _providerId = null;
      _model = null;
      _keyController.clear();
      _baseUrlController.clear();
      _resultMessage = null;
      _availableModels = const [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final providersAsync = ref.watch(aiProvidersProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Intelligenza artificiale')),
      body: providersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          onRetry: () => ref.invalidate(aiProvidersProvider),
        ),
        data: (providers) {
          if (!_loaded) {
            return const Center(child: CircularProgressIndicator());
          }
          final selected =
              providers.where((p) => p.id == _providerId).firstOrNull;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              _Intro(theme: theme),
              const SizedBox(height: 24),
              Text('Fornitore', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              ...providers.map(
                (p) => _ProviderTile(
                  provider: p,
                  selected: p.id == _providerId,
                  onTap: () => _selectProvider(p),
                ),
              ),
              if (selected != null) ...[
                const SizedBox(height: 28),
                if (selected.requiresKey) ...[
                  _KeyField(
                    controller: _keyController,
                    visible: _keyVisible,
                    onToggleVisibility: () =>
                        setState(() => _keyVisible = !_keyVisible),
                    provider: selected,
                  ),
                  const SizedBox(height: 12),
                  if (selected.apiKeyUrl.isNotEmpty)
                    _GetKeyLink(provider: selected),
                ],
                if (selected.allowsCustomBaseUrl) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _baseUrlController,
                    decoration: InputDecoration(
                      labelText: 'Indirizzo del servizio (facoltativo)',
                      hintText: selected.id == 'ollama'
                          ? 'http://192.168.1.10:11434/v1'
                          : 'Lascia vuoto per usare quello predefinito',
                      helperText: selected.id == 'ollama'
                          ? 'Il telefono deve poter raggiungere il computer sulla stessa rete.'
                          : null,
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.url,
                  ),
                ],
                const SizedBox(height: 20),
                _ModelSelector(
                  models: _availableModels.isNotEmpty
                      ? _availableModels
                      : selected.suggestedModels,
                  value: _model,
                  onChanged: (value) => setState(() => _model = value),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _testing ? null : _testAndSave,
                  icon: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: Text(
                      _testing ? 'Verifica in corso…' : 'Verifica e salva'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                if (_resultMessage != null) ...[
                  const SizedBox(height: 16),
                  _ResultBanner(message: _resultMessage!, success: _resultOk),
                ],
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _removeKey,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Rimuovi la chiave da questo dispositivo'),
                  style: TextButton.styleFrom(
                      foregroundColor: AppColors.errorText),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  final ThemeData theme;
  const _Intro({required this.theme});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_outline,
                  size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'La chiave resta su questo dispositivo',
                style: theme.textTheme.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Savy non la salva sui propri server: viaggia solo, a ogni richiesta, '
            'verso il fornitore che scegli. Dovrai reinserirla sugli altri tuoi '
            'dispositivi, e i costi restano sul tuo account.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          Text(
            'Senza chiave l\'app funziona lo stesso: le spese vengono riconosciute '
            'dai nomi dei negozi e il coach risponde con i conti sul tuo saldo.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ProviderTile extends StatelessWidget {
  final AiProvider provider;
  final bool selected;
  final VoidCallback onTap;

  const _ProviderTile({
    required this.provider,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.10)
          : theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : AppColors.divider,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        title: Text(provider.label, style: theme.textTheme.titleSmall),
        subtitle: provider.note.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(provider.note, style: theme.textTheme.bodySmall),
              ),
        trailing: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? theme.colorScheme.primary : AppColors.textTertiary,
        ),
      ),
    );
  }
}

class _KeyField extends StatelessWidget {
  final TextEditingController controller;
  final bool visible;
  final VoidCallback onToggleVisibility;
  final AiProvider provider;

  const _KeyField({
    required this.controller,
    required this.visible,
    required this.onToggleVisibility,
    required this.provider,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: !visible,
      autocorrect: false,
      enableSuggestions: false,
      // Evita che la tastiera memorizzi la chiave fra i suggerimenti.
      keyboardType: TextInputType.visiblePassword,
      decoration: InputDecoration(
        labelText: 'Chiave API di ${provider.label}',
        border: const OutlineInputBorder(),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Incolla',
              icon: const Icon(Icons.content_paste),
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final text = data?.text?.trim();
                if (text != null && text.isNotEmpty) controller.text = text;
              },
            ),
            IconButton(
              tooltip: visible ? 'Nascondi' : 'Mostra',
              icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
              onPressed: onToggleVisibility,
            ),
          ],
        ),
      ),
    );
  }
}

class _GetKeyLink extends StatelessWidget {
  final AiProvider provider;
  const _GetKeyLink({required this.provider});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => launchUrl(
          Uri.parse(provider.apiKeyUrl),
          mode: LaunchMode.externalApplication,
        ),
        icon: const Icon(Icons.open_in_new, size: 16),
        label: Text('Dove trovo la chiave di ${provider.label}?'),
      ),
    );
  }
}

class _ModelSelector extends StatelessWidget {
  final List<String> models;
  final String? value;
  final ValueChanged<String?> onChanged;

  const _ModelSelector({
    required this.models,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (models.isEmpty) return const SizedBox.shrink();
    // Il modello salvato può non essere più fra quelli disponibili: senza
    // questo controllo il menu a discesa andrebbe in errore.
    final current = models.contains(value) ? value : models.first;

    return DropdownButtonFormField<String>(
      initialValue: current,
      decoration: const InputDecoration(
        labelText: 'Modello',
        border: OutlineInputBorder(),
        helperText: 'I modelli più piccoli costano meno e rispondono prima.',
      ),
      items: models
          .map((m) => DropdownMenuItem(value: m, child: Text(m)))
          .toList(growable: false),
      onChanged: onChanged,
    );
  }
}

class _ResultBanner extends StatelessWidget {
  final String message;
  final bool success;

  const _ResultBanner({required this.message, required this.success});

  @override
  Widget build(BuildContext context) {
    final color = success ? AppColors.successText : AppColors.errorText;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            success ? Icons.check_circle_outline : Icons.error_outline,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final VoidCallback onRetry;
  const _ErrorState({required this.onRetry});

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
              'Non riesco a caricare l\'elenco dei fornitori. '
              'Controlla la connessione e riprova.',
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
