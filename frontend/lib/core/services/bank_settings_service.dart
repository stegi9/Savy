import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'storage_helper.dart';

/// L'applicazione Enable Banking dell'utente.
class BankSettings {
  final String? appId;

  /// La chiave privata in PEM, così come l'ha scaricata il browser.
  final String? privateKey;
  final String? appName;

  const BankSettings({this.appId, this.privateKey, this.appName});

  bool get isUsable =>
      (appId?.isNotEmpty ?? false) && (privateKey?.isNotEmpty ?? false);
}

/// Custodisce ID e chiave dell'applicazione Enable Banking sul dispositivo.
///
/// Come per la chiave AI, il server di Savy non li salva: arrivano come
/// intestazioni solo nelle richieste che parlano con la banca. Chi ha la
/// chiave può leggere i movimenti dei conti collegati, quindi sta nel
/// portachiavi del sistema e non in una preferenza qualunque.
class BankSettingsService {
  static const _keyAppId = 'bank_app_id';
  static const _keyPrivateKey = 'bank_private_key';
  static const _keyAppName = 'bank_app_name';

  static const headerAppId = 'X-Bank-App-Id';
  static const headerKey = 'X-Bank-Key';

  final FlutterSecureStorage _storage;

  BankSettingsService({FlutterSecureStorage? storage})
      : _storage = storage ?? StorageHelper.instance;

  Future<BankSettings> load() async {
    try {
      final results = await Future.wait([
        _storage.read(key: _keyAppId),
        _storage.read(key: _keyPrivateKey),
        _storage.read(key: _keyAppName),
      ]);
      return BankSettings(
        appId: results[0],
        privateKey: results[1],
        appName: results[2],
      );
    } catch (_) {
      // Portachiavi non disponibile: l'app funziona, senza banca.
      return const BankSettings();
    }
  }

  Future<void> save(BankSettings settings) async {
    await _storage.write(key: _keyAppId, value: settings.appId);
    await _storage.write(key: _keyPrivateKey, value: settings.privateKey);
    await _storage.write(key: _keyAppName, value: settings.appName);
  }

  Future<void> clear() async {
    await Future.wait([
      _storage.delete(key: _keyAppId),
      _storage.delete(key: _keyPrivateKey),
      _storage.delete(key: _keyAppName),
    ]);
  }

  /// La chiave è un PEM su più righe, che un'intestazione HTTP non ammette:
  /// viaggia in base64.
  static Map<String, String> headers(String appId, String privateKey) => {
        headerAppId: appId.trim(),
        headerKey: base64Encode(utf8.encode(privateKey)),
      };

  static Map<String, String> headersFor(BankSettings settings) =>
      settings.isUsable
          ? headers(settings.appId!, settings.privateKey!)
          : const {};
}
