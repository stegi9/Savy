import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_lock_service.dart';

class AppLockState {
  /// Il blocco è configurato (esiste un PIN).
  final bool enabled;

  /// Si può sbloccare anche con impronta o volto.
  final bool biometric;

  /// In questo momento l'app va sbloccata prima di mostrare qualcosa.
  final bool locked;

  /// Finché non si è letto lo stato dal secure storage non si sa se
  /// bloccare: mostrare i dati e coprirli un attimo dopo sarebbe peggio.
  final bool loading;

  const AppLockState({
    this.enabled = false,
    this.biometric = false,
    this.locked = false,
    this.loading = true,
  });

  AppLockState copyWith({
    bool? enabled,
    bool? biometric,
    bool? locked,
    bool? loading,
  }) {
    return AppLockState(
      enabled: enabled ?? this.enabled,
      biometric: biometric ?? this.biometric,
      locked: locked ?? this.locked,
      loading: loading ?? this.loading,
    );
  }
}

final appLockServiceProvider =
    Provider<AppLockService>((_) => AppLockService());

final appLockProvider =
    StateNotifierProvider<AppLockNotifier, AppLockState>((ref) {
  return AppLockNotifier(ref.watch(appLockServiceProvider));
});

class AppLockNotifier extends StateNotifier<AppLockState> {
  final AppLockService _service;

  /// Dopo quanto tempo in secondo piano l'app si richiude. Sotto questa
  /// soglia (una notifica, un cambio di app al volo) non chiede niente.
  static const Duration graceOnResume = Duration(seconds: 30);

  DateTime? _inSecondoPianoDa;

  AppLockNotifier(this._service) : super(const AppLockState()) {
    _carica();
  }

  Future<void> _carica() async {
    final enabled = await _service.isEnabled;
    final biometric = enabled && await _service.biometricEnabled;
    state = AppLockState(
      enabled: enabled,
      biometric: biometric,
      locked: enabled,
      loading: false,
    );
  }

  Future<void> enable(String pin) async {
    await _service.setPin(pin);
    state = state.copyWith(enabled: true, locked: false);
  }

  Future<void> disable() async {
    await _service.disable();
    state = state.copyWith(enabled: false, biometric: false, locked: false);
  }

  Future<void> setBiometric(bool value) async {
    await _service.setBiometricEnabled(value);
    state = state.copyWith(biometric: value);
  }

  Future<bool> unlockWithPin(String pin) async {
    final ok = await _service.verify(pin);
    if (ok) state = state.copyWith(locked: false);
    return ok;
  }

  /// Da chiamare dopo che l'autenticazione biometrica è riuscita.
  void unlock() => state = state.copyWith(locked: false);

  void lock() {
    if (state.enabled) state = state.copyWith(locked: true);
  }

  void onPaused() => _inSecondoPianoDa ??= DateTime.now();

  void onResumed() {
    final da = _inSecondoPianoDa;
    _inSecondoPianoDa = null;
    if (da != null && DateTime.now().difference(da) >= graceOnResume) lock();
  }
}
