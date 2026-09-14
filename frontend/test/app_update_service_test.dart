import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/services/app_update_service.dart';

void main() {
  group('numero di build installato', () {
    test('ignora il prefisso che --split-per-abi aggiunge al versionCode', () {
      // L'APK arm64 della build 33 dichiara versionCode 2033: confrontato
      // con la build 34 di latest.json sembrava più recente, e l'app non
      // proponeva mai l'aggiornamento.
      expect(
        AppUpdateService.buildInstallata(
            version: '1.0.33', buildNumber: '2033'),
        33,
      );
      expect(
        AppUpdateService.buildInstallata(
            version: '1.0.33', buildNumber: '1033'),
        33,
      );
    });

    test('regge oltre la millesima build', () {
      expect(
        AppUpdateService.buildInstallata(
            version: '1.0.1204', buildNumber: '3204'),
        1204,
      );
    });

    test('senza un nome di versione numerico usa il versionCode', () {
      expect(
        AppUpdateService.buildInstallata(
            version: '1.0.0-dev', buildNumber: '7'),
        7,
      );
    });
  });
}
