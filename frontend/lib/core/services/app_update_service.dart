import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Aggiornamento dell'app Android fuori dallo store.
///
/// A ogni pubblicazione la CI carica accanto alla PWA un file
/// `app/latest.json` con il numero di build e l'indirizzo dell'APK. L'app
/// lo legge all'avvio e, se la build online è più recente della propria,
/// propone di scaricarla e aprirla: da lì ci pensa l'installer di Android,
/// che accetta l'aggiornamento perché la firma è la stessa.
class AppUpdateService {
  /// Origine da cui leggere `app/latest.json`. È la stessa della PWA.
  static const String baseUrl = String.fromEnvironment(
    'APP_UPDATE_URL',
    defaultValue: 'https://savy.stefano-1806.workers.dev',
  );

  final Dio _dio;

  AppUpdateService([Dio? dio])
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(minutes: 3),
            ));

  /// Solo l'APK installato a mano si aggiorna così: sul web e su iPhone
  /// l'aggiornamento arriva da solo con la PWA.
  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Il numero di build dell'app installata, confrontabile con latest.json.
  ///
  /// Non è il versionCode: con `--split-per-abi` Flutter ci aggiunge
  /// davanti il codice del processore (arm64 vale 2000), e la build 33
  /// risultava 2033, sempre «più nuova» di qualunque build pubblicata. La
  /// CI mette il contatore anche nel nome di versione, `1.0.N`, che non
  /// viene toccato: si legge da lì.
  static int buildInstallata({
    required String version,
    required String buildNumber,
  }) {
    final dalNome = int.tryParse(version.split('.').last);
    return dalNome ?? int.tryParse(buildNumber) ?? 0;
  }

  /// La versione disponibile online, se è più nuova di quella installata.
  Future<AppUpdate?> check() async {
    if (!supported) return null;
    try {
      final info = await PackageInfo.fromPlatform();
      final installata = buildInstallata(
        version: info.version,
        buildNumber: info.buildNumber,
      );

      // Il parametro evita che una cache intermedia serva un file vecchio.
      final risposta = await _dio.get<Map<String, dynamic>>(
        '$baseUrl/app/latest.json',
        queryParameters: {'t': DateTime.now().millisecondsSinceEpoch},
        options: Options(responseType: ResponseType.json),
      );
      final dati = risposta.data;
      if (dati == null) return null;

      final build = (dati['build'] as num?)?.toInt() ?? 0;
      if (build <= installata) return null;

      final apk = dati['apk']?.toString() ?? 'app/savy.apk';
      return AppUpdate(
        build: build,
        version: dati['version']?.toString() ?? '$build',
        notes: dati['notes']?.toString(),
        apkUrl: apk.startsWith('http') ? apk : '$baseUrl/$apk',
      );
    } catch (_) {
      // Niente rete, o il file non c'è ancora: si riprova al prossimo avvio.
      return null;
    }
  }

  /// Scarica l'APK e lo consegna all'installer di sistema.
  ///
  /// [onProgress] riceve la frazione scaricata, da 0 a 1.
  Future<void> install(
    AppUpdate update, {
    ValueChanged<double>? onProgress,
  }) async {
    final cartella = await getTemporaryDirectory();
    final file = File('${cartella.path}/savy-${update.build}.apk');

    await _dio.download(
      update.apkUrl,
      file.path,
      onReceiveProgress: (ricevuti, totali) {
        if (totali > 0) onProgress?.call(ricevuti / totali);
      },
    );

    final esito = await OpenFilex.open(
      file.path,
      type: 'application/vnd.android.package-archive',
    );
    if (esito.type != ResultType.done) {
      throw AppUpdateException(esito.message);
    }
  }
}

class AppUpdate {
  final int build;
  final String version;
  final String? notes;
  final String apkUrl;

  const AppUpdate({
    required this.build,
    required this.version,
    required this.apkUrl,
    this.notes,
  });
}

class AppUpdateException implements Exception {
  final String message;
  const AppUpdateException(this.message);

  @override
  String toString() => message;
}
