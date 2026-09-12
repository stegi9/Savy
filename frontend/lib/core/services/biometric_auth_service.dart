import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

/// Sblocco biometrico: Face ID, Touch ID o impronta digitale.
///
/// Non esiste sul web: il browser non dà accesso ai sensori biometrici, e la
/// PWA installata su iPhone resta a tutti gli effetti una pagina web. Chi usa
/// Savy da iPhone non avrà quindi Face ID; il blocco con PIN, previsto come
/// alternativa, vale su tutte le piattaforme.
class BiometricAuthService {
  final LocalAuthentication _auth = LocalAuthentication();

  /// Vero se la piattaforma può offrire lo sblocco biometrico.
  ///
  /// Sul web si risponde subito di no, senza interrogare il plugin: la
  /// chiamata solleverebbe un'eccezione, e affidarsi al blocco try/catch per
  /// un caso previsto rende più difficile accorgersi di quelli imprevisti.
  bool get isSupportedPlatform => !kIsWeb;

  /// Verifica se il dispositivo può usare la biometria.
  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      final canCheckBiometrics = await _auth.canCheckBiometrics;
      final isDeviceSupported = await _auth.isDeviceSupported();
      return canCheckBiometrics && isDeviceSupported;
    } catch (e) {
      if (kDebugMode) {
        print('Biometric check error: $e');
      }
      return false;
    }
  }

  /// Get available biometric types (face, fingerprint, iris)
  Future<List<BiometricType>> getAvailableBiometrics() async {
    if (kIsWeb) return const [];
    try {
      return await _auth.getAvailableBiometrics();
    } catch (e) {
      if (kDebugMode) {
        print('Get biometrics error: $e');
      }
      return [];
    }
  }

  /// Authenticate with biometrics
  /// Returns true if authentication successful
  Future<bool> authenticate({
    String reason = 'Conferma la tua identità',
    bool useErrorDialogs = true,
    bool stickyAuth = true,
  }) async {
    try {
      final isAvailable = await this.isAvailable();
      if (!isAvailable) {
        return false;
      }

      return await _auth.authenticate(
        localizedReason: reason,
        options: AuthenticationOptions(
          useErrorDialogs: useErrorDialogs,
          stickyAuth: stickyAuth,
          biometricOnly: true,
        ),
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Autenticazione biometrica',
            cancelButton: 'Annulla',
            biometricHint: 'Verifica identità',
            biometricNotRecognized: 'Non riconosciuto',
            biometricSuccess: 'Successo!',
          ),
          IOSAuthMessages(
            cancelButton: 'Annulla',
            goToSettingsButton: 'Impostazioni',
            goToSettingsDescription:
                'Abilita Face ID o Touch ID nelle impostazioni',
            lockOut: 'Riprova più tardi',
          ),
        ],
      );
    } on PlatformException catch (e) {
      if (kDebugMode) {
        print('Biometric auth error: ${e.code} - ${e.message}');
      }
      return false;
    } catch (e) {
      if (kDebugMode) {
        print('Biometric auth unexpected error: $e');
      }
      return false;
    }
  }

  /// Get biometric type string for UI display
  Future<String> getBiometricTypeString() async {
    final biometrics = await getAvailableBiometrics();

    if (biometrics.contains(BiometricType.face)) {
      return 'Face ID';
    } else if (biometrics.contains(BiometricType.fingerprint)) {
      return 'Impronta digitale';
    } else if (biometrics.contains(BiometricType.iris)) {
      return 'Scansione iride';
    } else if (biometrics.contains(BiometricType.strong)) {
      return 'Biometria';
    } else {
      return 'Autenticazione biometrica';
    }
  }

  /// Check if Face ID specifically is available (iOS)
  Future<bool> hasFaceID() async {
    final biometrics = await getAvailableBiometrics();
    return biometrics.contains(BiometricType.face);
  }

  /// Check if Touch ID/Fingerprint specifically is available
  Future<bool> hasFingerprint() async {
    final biometrics = await getAvailableBiometrics();
    return biometrics.contains(BiometricType.fingerprint);
  }
}
