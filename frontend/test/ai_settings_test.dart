import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/services/ai_settings_service.dart';

// Chiave finta, con la forma di una vera per far scattare gli stessi
// controlli. Non appartiene a nessun account.
const _fakeKey = 'AIzaSyDUMMY0000000000000000000000000000';

void main() {
  group('AiSettings · stato della configurazione', () {
    test('senza nulla non è utilizzabile', () {
      const settings = AiSettings();
      expect(settings.isConfigured, isFalse);
      expect(settings.isUsable, isFalse);
    });

    test('un fornitore senza chiave non basta', () {
      const settings = AiSettings(provider: 'gemini');
      expect(settings.isConfigured, isFalse);
    });

    test('fornitore più chiave è configurato', () {
      const settings = AiSettings(provider: 'gemini', apiKey: _fakeKey);
      expect(settings.isConfigured, isTrue);
      expect(settings.isUsable, isTrue);
    });

    test('Ollama è utilizzabile senza chiave perché gira in locale', () {
      const settings = AiSettings(provider: 'ollama');
      expect(settings.isConfigured, isFalse);
      expect(settings.isUsable, isTrue);
    });
  });

  group('AiSettings · la chiave non viene mostrata', () {
    test('in maschera restano solo le ultime quattro cifre', () {
      const settings = AiSettings(provider: 'gemini', apiKey: _fakeKey);
      final masked = settings.maskedKey;
      expect(masked, isNot(contains(_fakeKey)));
      expect(masked.endsWith(_fakeKey.substring(_fakeKey.length - 4)), isTrue);
      // Deve restare riconoscibile che una chiave c'è.
      expect(masked, contains('•'));
    });

    test('una chiave corta viene nascosta del tutto', () {
      const settings = AiSettings(provider: 'gemini', apiKey: 'abc123');
      expect(settings.maskedKey, '••••');
      expect(settings.maskedKey, isNot(contains('abc')));
    });

    test('senza chiave la maschera è vuota', () {
      const settings = AiSettings(provider: 'ollama');
      expect(settings.maskedKey, isEmpty);
    });
  });

  group('AiSettingsService · intestazioni', () {
    test('senza configurazione non si aggiunge alcuna intestazione', () {
      // Importante: la richiesta deve partire lo stesso, e il backend
      // risponderà senza AI.
      expect(AiSettingsService.headers(const AiSettings()), isEmpty);
    });

    test('con la configurazione completa le intestazioni ci sono tutte', () {
      const settings = AiSettings(
        provider: 'gemini',
        apiKey: _fakeKey,
        model: 'gemini-2.0-flash',
      );
      final headers = AiSettingsService.headers(settings);
      expect(headers['X-AI-Provider'], 'gemini');
      expect(headers['X-AI-Key'], _fakeKey);
      expect(headers['X-AI-Model'], 'gemini-2.0-flash');
      // L'indirizzo personalizzato non c'è: non va inviato vuoto.
      expect(headers.containsKey('X-AI-Base-Url'), isFalse);
    });

    test('Ollama invia il fornitore ma nessuna chiave', () {
      const settings = AiSettings(
        provider: 'ollama',
        baseUrl: 'http://192.168.1.10:11434/v1',
      );
      final headers = AiSettingsService.headers(settings);
      expect(headers['X-AI-Provider'], 'ollama');
      expect(headers.containsKey('X-AI-Key'), isFalse);
      expect(headers['X-AI-Base-Url'], 'http://192.168.1.10:11434/v1');
    });

    test('i campi vuoti non diventano intestazioni vuote', () {
      const settings =
          AiSettings(provider: 'gemini', apiKey: _fakeKey, model: '');
      final headers = AiSettingsService.headers(settings);
      expect(headers.containsKey('X-AI-Model'), isFalse);
    });
  });

  group('AiSettingsService · lettura dei fornitori', () {
    test('decodifica la risposta del backend', () {
      final providers = AiSettingsService.parseProviders({
        'providers': [
          {
            'id': 'gemini',
            'label': 'Google Gemini',
            'default_model': 'gemini-2.0-flash',
            'suggested_models': ['gemini-2.0-flash', 'gemini-2.5-pro'],
            'api_key_url': 'https://aistudio.google.com/apikey',
            'note': 'Ha un piano gratuito.',
            'requires_key': true,
            'allows_custom_base_url': false,
          },
        ],
        'default_provider': 'gemini',
      });

      expect(providers, hasLength(1));
      expect(providers.first.id, 'gemini');
      expect(providers.first.suggestedModels, contains('gemini-2.5-pro'));
      expect(providers.first.requiresKey, isTrue);
      expect(providers.first.allowsCustomBaseUrl, isFalse);
    });

    test('tollera i campi mancanti senza andare in errore', () {
      // Un backend più vecchio, o più nuovo, non deve far crollare l'app.
      final providers = AiSettingsService.parseProviders({
        'providers': [
          {'id': 'x', 'label': 'Sconosciuto'}
        ],
        'default_provider': 'x',
      });
      expect(providers.first.suggestedModels, isEmpty);
      expect(providers.first.requiresKey, isTrue);
    });
  });
}
