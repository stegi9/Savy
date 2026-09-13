import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/providers/app_lock_provider.dart';
import 'package:savy_frontend/core/services/app_lock_service.dart';

/// Secure storage in memoria: i test non devono toccare il keychain.
class _MemoryStorage implements FlutterSecureStorage {
  final Map<String, String> _dati = {};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _dati[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _dati.remove(key);
    } else {
      _dati[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _dati.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  group('AppLockService', () {
    late _MemoryStorage storage;
    late AppLockService service;

    setUp(() {
      storage = _MemoryStorage();
      service = AppLockService(storage: storage);
    });

    test('parte spento', () async {
      expect(await service.isEnabled, isFalse);
      expect(await service.verify('1234'), isFalse);
    });

    test('accetta solo quattro cifre', () {
      expect(AppLockService.isValidPin('1234'), isTrue);
      expect(AppLockService.isValidPin('123'), isFalse);
      expect(AppLockService.isValidPin('12a4'), isFalse);
      expect(() => service.setPin('12'), throwsArgumentError);
    });

    test('verifica il PIN giusto e rifiuta gli altri', () async {
      await service.setPin('4821');
      expect(await service.isEnabled, isTrue);
      expect(await service.verify('4821'), isTrue);
      expect(await service.verify('4822'), isFalse);
    });

    test('non salva il PIN in chiaro', () async {
      await service.setPin('4821');
      expect(storage._dati.values, isNot(contains('4821')));
      expect(storage._dati.values.any((v) => v.contains('4821')), isFalse);
    });

    test('lo stesso PIN produce hash diversi grazie al sale', () async {
      await service.setPin('4821');
      final primo = storage._dati['app_lock_pin_hash'];
      await service.setPin('4821');
      expect(storage._dati['app_lock_pin_hash'], isNot(primo));
      expect(await service.verify('4821'), isTrue);
    });

    test('disabilitare cancella tutto, biometria compresa', () async {
      await service.setPin('4821');
      await service.setBiometricEnabled(true);
      expect(await service.biometricEnabled, isTrue);
      await service.disable();
      expect(await service.isEnabled, isFalse);
      expect(await service.biometricEnabled, isFalse);
      expect(storage._dati, isEmpty);
    });
  });

  group('AppLockNotifier', () {
    test('senza PIN non blocca mai', () async {
      final n = AppLockNotifier(AppLockService(storage: _MemoryStorage()));
      await Future<void>.delayed(Duration.zero);
      expect(n.state.loading, isFalse);
      expect(n.state.locked, isFalse);
      n.lock();
      expect(n.state.locked, isFalse);
    });

    test('con un PIN parte bloccato e si sblocca solo con quello giusto',
        () async {
      final storage = _MemoryStorage();
      await AppLockService(storage: storage).setPin('1111');
      final n = AppLockNotifier(AppLockService(storage: storage));
      await Future<void>.delayed(Duration.zero);
      expect(n.state.locked, isTrue);
      expect(await n.unlockWithPin('2222'), isFalse);
      expect(n.state.locked, isTrue);
      expect(await n.unlockWithPin('1111'), isTrue);
      expect(n.state.locked, isFalse);
    });

    test('un passaggio breve in secondo piano non richiude', () async {
      final storage = _MemoryStorage();
      await AppLockService(storage: storage).setPin('1111');
      final n = AppLockNotifier(AppLockService(storage: storage));
      await Future<void>.delayed(Duration.zero);
      await n.unlockWithPin('1111');
      n.onPaused();
      n.onResumed();
      expect(n.state.locked, isFalse);
    });
  });
}
