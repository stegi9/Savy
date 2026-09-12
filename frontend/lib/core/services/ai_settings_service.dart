import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'storage_helper.dart';

/// Un fornitore di AI, così come lo descrive il backend.
class AiProvider {
  final String id;
  final String label;
  final String defaultModel;
  final List<String> suggestedModels;
  final String apiKeyUrl;
  final String note;
  final bool requiresKey;
  final bool allowsCustomBaseUrl;

  const AiProvider({
    required this.id,
    required this.label,
    required this.defaultModel,
    required this.suggestedModels,
    required this.apiKeyUrl,
    required this.note,
    required this.requiresKey,
    required this.allowsCustomBaseUrl,
  });

  factory AiProvider.fromJson(Map<String, dynamic> json) => AiProvider(
        id: json['id'] as String,
        label: json['label'] as String,
        defaultModel: json['default_model'] as String? ?? '',
        suggestedModels:
            (json['suggested_models'] as List?)?.cast<String>() ?? const [],
        apiKeyUrl: json['api_key_url'] as String? ?? '',
        note: json['note'] as String? ?? '',
        requiresKey: json['requires_key'] as bool? ?? true,
        allowsCustomBaseUrl: json['allows_custom_base_url'] as bool? ?? false,
      );
}

/// La configurazione AI scelta dall'utente.
class AiSettings {
  final String? provider;
  final String? apiKey;
  final String? model;
  final String? baseUrl;

  const AiSettings({this.provider, this.apiKey, this.model, this.baseUrl});

  /// Vero quando c'è abbastanza per fare una chiamata.
  bool get isConfigured =>
      provider != null && provider!.isNotEmpty && (apiKey?.isNotEmpty ?? false);

  /// Ollama gira sul computer dell'utente e non richiede chiave.
  bool get isLocalProvider => provider == 'ollama';

  bool get isUsable => isConfigured || (isLocalProvider && provider != null);

  /// Solo le ultime quattro cifre, per mostrare che una chiave c'è senza
  /// rimetterla sullo schermo.
  String get maskedKey {
    final key = apiKey;
    if (key == null || key.isEmpty) return '';
    if (key.length <= 8) return '••••';
    return '••••••••${key.substring(key.length - 4)}';
  }

  AiSettings copyWith({
    String? provider,
    String? apiKey,
    String? model,
    String? baseUrl,
  }) =>
      AiSettings(
        provider: provider ?? this.provider,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
        baseUrl: baseUrl ?? this.baseUrl,
      );
}

/// Custodisce la configurazione AI sul dispositivo.
///
/// La chiave dell'utente non lascia mai il telefono se non come intestazione
/// di una richiesta verso il fornitore che ha scelto: il server di Savy non
/// la salva e non può leggerla in un secondo momento. Per questo vive nel
/// portachiavi del sistema operativo — Keychain su iOS, EncryptedSharedPreferences
/// su Android — e non in una preferenza qualunque.
class AiSettingsService {
  static const _keyProvider = 'ai_provider';
  static const _keyApiKey = 'ai_api_key';
  static const _keyModel = 'ai_model';
  static const _keyBaseUrl = 'ai_base_url';

  final FlutterSecureStorage _storage;

  AiSettingsService({FlutterSecureStorage? storage})
      : _storage = storage ?? StorageHelper.instance;

  Future<AiSettings> load() async {
    try {
      final results = await Future.wait([
        _storage.read(key: _keyProvider),
        _storage.read(key: _keyApiKey),
        _storage.read(key: _keyModel),
        _storage.read(key: _keyBaseUrl),
      ]);
      return AiSettings(
        provider: results[0],
        apiKey: results[1],
        model: results[2],
        baseUrl: results[3],
      );
    } catch (_) {
      // Il portachiavi può non essere disponibile: su un browser in
      // navigazione privata, o subito dopo un riavvio prima dello sblocco.
      // Senza configurazione l'app funziona comunque, solo senza AI.
      return const AiSettings();
    }
  }

  Future<void> save(AiSettings settings) async {
    await _storage.write(key: _keyProvider, value: settings.provider);
    await _storage.write(key: _keyApiKey, value: settings.apiKey);
    await _storage.write(key: _keyModel, value: settings.model);
    await _storage.write(key: _keyBaseUrl, value: settings.baseUrl);
  }

  /// Cancella la configurazione, chiave compresa.
  Future<void> clear() async {
    await Future.wait([
      _storage.delete(key: _keyProvider),
      _storage.delete(key: _keyApiKey),
      _storage.delete(key: _keyModel),
      _storage.delete(key: _keyBaseUrl),
    ]);
  }

  /// Intestazioni da allegare alle richieste che usano l'AI.
  ///
  /// Restituisce una mappa vuota se non c'è configurazione: le richieste
  /// partono lo stesso e il backend risponde senza AI.
  static Map<String, String> headers(AiSettings settings) {
    if (!settings.isUsable) return const {};
    return {
      'X-AI-Provider': settings.provider!,
      if (settings.apiKey?.isNotEmpty ?? false) 'X-AI-Key': settings.apiKey!,
      if (settings.model?.isNotEmpty ?? false) 'X-AI-Model': settings.model!,
      if (settings.baseUrl?.isNotEmpty ?? false)
        'X-AI-Base-Url': settings.baseUrl!,
    };
  }

  /// Decodifica l'elenco dei fornitori restituito dal backend.
  static List<AiProvider> parseProviders(dynamic payload) {
    final data = payload is String ? jsonDecode(payload) : payload;
    final list = (data as Map<String, dynamic>)['providers'] as List;
    return list
        .map((e) => AiProvider.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }
}
