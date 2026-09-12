import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/ai_settings_service.dart';
import 'app_providers.dart';

final aiSettingsServiceProvider = Provider<AiSettingsService>(
  (ref) => AiSettingsService(),
);

/// Elenco dei fornitori supportati, chiesto al backend.
///
/// Sta sul server e non nell'app perché aggiungere un fornitore non debba
/// richiedere di ripubblicare l'app su tutti i dispositivi.
final aiProvidersProvider = FutureProvider<List<AiProvider>>((ref) async {
  final api = ref.watch(apiClientProvider);
  return api.getAiProviders();
});

/// Configurazione AI salvata sul dispositivo.
final aiSettingsProvider =
    AsyncNotifierProvider<AiSettingsNotifier, AiSettings>(
  AiSettingsNotifier.new,
);

class AiSettingsNotifier extends AsyncNotifier<AiSettings> {
  @override
  Future<AiSettings> build() => ref.read(aiSettingsServiceProvider).load();

  Future<void> save(AiSettings settings) async {
    await ref.read(aiSettingsServiceProvider).save(settings);
    state = AsyncData(settings);
  }

  Future<void> clear() async {
    await ref.read(aiSettingsServiceProvider).clear();
    state = const AsyncData(AiSettings());
  }
}

/// Vero quando l'utente ha una configurazione AI utilizzabile.
///
/// Serve alle schermate per decidere se mostrare l'invito a configurarla.
final aiConfiguredProvider = Provider<bool>((ref) {
  return ref.watch(aiSettingsProvider).maybeWhen(
        data: (settings) => settings.isUsable,
        orElse: () => false,
      );
});
