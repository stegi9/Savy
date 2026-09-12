import 'package:flutter/foundation.dart';

/// Configurazione che dipende dall'ambiente.
///
/// L'indirizzo del backend è definito **qui e solo qui**. In precedenza era
/// scritto a mano in quattro punti diversi, tutti puntati all'emulatore
/// Android: su un telefono vero, sul web o su iPhone l'app non raggiungeva
/// nulla.
///
/// In produzione si passa al momento della compilazione:
///
///   flutter build web --dart-define=API_BASE_URL=https://savy-api.onrender.com
///   flutter build apk --dart-define=API_BASE_URL=https://savy-api.onrender.com
class Env {
  const Env._();

  /// Indirizzo del backend, senza barra finale e senza il prefisso di
  /// versione: quello viene aggiunto da [apiBaseUrl].
  static const String _configuredHost = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static const String apiVersionPrefix = '/api/v1';

  /// Indirizzo completo a cui puntano le chiamate API.
  static String get apiBaseUrl => '$host$apiVersionPrefix';

  /// Host del backend.
  ///
  /// Senza API_BASE_URL si sceglie un default ragionevole per l'ambiente di
  /// sviluppo in uso, perché avviare il progetto appena clonato funzioni
  /// senza dover passare parametri.
  static String get host {
    if (_configuredHost.isNotEmpty) {
      return _configuredHost.endsWith('/')
          ? _configuredHost.substring(0, _configuredHost.length - 1)
          : _configuredHost;
    }
    return _developmentHost;
  }

  static String get _developmentHost {
    // Sul web la pagina e l'API vengono servite da origini diverse solo in
    // sviluppo; in produzione API_BASE_URL è sempre impostato.
    if (kIsWeb) return 'http://localhost:8000';

    // 10.0.2.2 è l'indirizzo con cui l'emulatore Android raggiunge il
    // computer che lo ospita. Il simulatore iOS e il desktop usano invece
    // localhost normalmente.
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://localhost:8000';
  }

  /// Vero quando l'app parla con un backend locale.
  ///
  /// Serve a mostrare un avviso in sviluppo e a non insistere con richieste
  /// verso un server che su un dispositivo reale non esiste.
  static bool get isLocalBackend =>
      host.contains('localhost') ||
      host.contains('127.0.0.1') ||
      host.contains('10.0.2.2');

  /// Vero in una build di produzione con un backend remoto configurato.
  static bool get isProduction => _configuredHost.isNotEmpty && !isLocalBackend;
}
