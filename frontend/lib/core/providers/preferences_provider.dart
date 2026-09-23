import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_strings.dart';

// State class to hold preferences
class PreferencesState {
  final ThemeMode themeMode;
  final Locale locale;

  const PreferencesState({
    required this.themeMode,
    required this.locale,
  });

  PreferencesState copyWith({
    ThemeMode? themeMode,
    Locale? locale,
  }) {
    return PreferencesState(
      themeMode: themeMode ?? this.themeMode,
      locale: locale ?? this.locale,
    );
  }
}

// Notifier to manage state
class PreferencesNotifier extends StateNotifier<PreferencesState> {
  final SharedPreferences _prefs;

  PreferencesNotifier(this._prefs)
      : super(const PreferencesState(
          themeMode: ThemeMode.light,
          locale: Locale('it'),
        )) {
    _loadPreferences();
  }

  void _loadPreferences() {
    // "Automatico" ha una chiave sua: la vecchia is_dark_mode sa dire solo
    // chiaro o scuro, e resta la fonte per chi non ha mai scelto altro.
    final seguiSistema = _prefs.getBool('theme_follows_system') ?? false;
    final isDark = _prefs.getBool('is_dark_mode') ?? false;
    // Load Locale
    final languageCode = _prefs.getString('language_code') ?? 'it';

    // Update State
    state = PreferencesState(
      themeMode: seguiSistema
          ? ThemeMode.system
          : (isDark ? ThemeMode.dark : ThemeMode.light),
      locale: Locale(languageCode),
    );

    // Update global string helper
    AppStrings.setLocale(languageCode);
  }

  Future<void> toggleTheme(bool isDark) =>
      setThemeMode(isDark ? ThemeMode.dark : ThemeMode.light);

  /// Chiaro, scuro o automatico, cioè come il sistema.
  Future<void> setThemeMode(ThemeMode mode) async {
    await _prefs.setBool('theme_follows_system', mode == ThemeMode.system);
    if (mode != ThemeMode.system) {
      await _prefs.setBool('is_dark_mode', mode == ThemeMode.dark);
    }
    state = state.copyWith(themeMode: mode);
  }

  Future<void> setLocale(String languageCode) async {
    if (!['it', 'en'].contains(languageCode)) return;

    await _prefs.setString('language_code', languageCode);
    state = state.copyWith(
      locale: Locale(languageCode),
    );
    AppStrings.setLocale(languageCode);
  }

  bool get isDarkMode => state.themeMode == ThemeMode.dark;
  bool get isItalian => state.locale.languageCode == 'it';
}

// Provider definition
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences must be overridden in main.dart');
});

final preferencesProvider =
    StateNotifierProvider<PreferencesNotifier, PreferencesState>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return PreferencesNotifier(prefs);
});

/// Indica se l'utente ha già visto l'introduzione.
///
/// Sta nelle SharedPreferences e non nel secure storage: non è un segreto, e
/// qui vengono caricate all'avvio dell'app, quindi il router può leggerlo in
/// modo sincrono. Prima era una lettura asincrona ripetuta a ogni singola
/// navigazione.
final onboardingCompletedProvider =
    NotifierProvider<OnboardingNotifier, bool>(OnboardingNotifier.new);

class OnboardingNotifier extends Notifier<bool> {
  static const _chiave = 'onboarding_completed';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(_chiave) ?? false;

  Future<void> completa() async {
    await ref.read(sharedPreferencesProvider).setBool(_chiave, true);
    state = true;
  }
}

/// Vero quando c'è da mostrare la guida ai primi passi: dalla registrazione
/// finché l'utente non la finisce o la salta.
///
/// Sta nelle SharedPreferences per lo stesso motivo dell'introduzione: il
/// router la legge in modo sincrono, al ritorno dal login.
final primiPassiProvider =
    NotifierProvider<PrimiPassiNotifier, bool>(PrimiPassiNotifier.new);

class PrimiPassiNotifier extends Notifier<bool> {
  static const _chiave = 'primi_passi_da_mostrare';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(_chiave) ?? false;

  /// Da chiamare prima del login di un account appena creato, così il
  /// router porta ai primi passi invece che alla dashboard.
  Future<void> daMostrare() async {
    await ref.read(sharedPreferencesProvider).setBool(_chiave, true);
    state = true;
  }

  Future<void> completa() async {
    await ref.read(sharedPreferencesProvider).setBool(_chiave, false);
    state = false;
  }
}
