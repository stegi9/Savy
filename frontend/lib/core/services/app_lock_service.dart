import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'storage_helper.dart';

/// Blocco dell'app con PIN.
///
/// Il PIN non viene mai salvato in chiaro: si conserva l'hash con un sale
/// casuale, nel secure storage. Chi legge la memoria del telefono trova
/// una stringa inutile, e due utenti con lo stesso PIN hanno hash diversi.
class AppLockService {
  static const _keyHash = 'app_lock_pin_hash';
  static const _keySalt = 'app_lock_pin_salt';
  static const _keyBiometric = 'app_lock_biometric';

  /// Cifre richieste. Quattro sono il compromesso fra comodità e
  /// robustezza per un blocco locale, che protegge da uno sguardo e non da
  /// un attacco.
  static const int pinLength = 4;

  final FlutterSecureStorage _storage;

  AppLockService({FlutterSecureStorage? storage})
      : _storage = storage ?? StorageHelper.instance;

  Future<bool> get isEnabled async =>
      (await _storage.read(key: _keyHash))?.isNotEmpty == true;

  Future<bool> get biometricEnabled async =>
      await _storage.read(key: _keyBiometric) == '1';

  Future<void> setBiometricEnabled(bool value) =>
      _storage.write(key: _keyBiometric, value: value ? '1' : '0');

  static bool isValidPin(String pin) =>
      pin.length == pinLength && int.tryParse(pin) != null;

  Future<void> setPin(String pin) async {
    if (!isValidPin(pin)) {
      throw ArgumentError('Il PIN deve avere $pinLength cifre');
    }
    final sale = _nuovoSale();
    await _storage.write(key: _keySalt, value: sale);
    await _storage.write(key: _keyHash, value: hash(pin, sale));
  }

  Future<bool> verify(String pin) async {
    final atteso = await _storage.read(key: _keyHash);
    final sale = await _storage.read(key: _keySalt);
    if (atteso == null || sale == null) return false;
    return hash(pin, sale) == atteso;
  }

  Future<void> disable() async {
    await _storage.delete(key: _keyHash);
    await _storage.delete(key: _keySalt);
    await _storage.delete(key: _keyBiometric);
  }

  static String hash(String pin, String sale) =>
      sha256.convert(utf8.encode('$sale:$pin')).toString();

  static String _nuovoSale() {
    final rnd = Random.secure();
    return base64Url.encode(List<int>.generate(16, (_) => rnd.nextInt(256)));
  }
}
