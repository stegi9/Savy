import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savy_frontend/core/widgets/savy_widgets.dart';

DioException _risposta(Object corpo, {int stato = 422}) {
  final richiesta = RequestOptions(path: '/auth/register');
  return DioException(
    requestOptions: richiesta,
    response: Response(
      requestOptions: richiesta,
      statusCode: stato,
      data: corpo,
    ),
  );
}

void main() {
  test('una frase del server si mostra così com\'è', () {
    final errore = _risposta({
      'detail': 'La password deve contenere almeno una lettera maiuscola.',
    });
    expect(
      savyErrorMessage(errore, 'Registrazione non riuscita. Riprova.'),
      'La password deve contenere almeno una lettera maiuscola.',
    );
  });

  test(
      'la lista di un server non aggiornato dice il motivo vero, '
      'non il ripiego', () {
    // La risposta che ha ricevuto chi non riusciva a registrarsi.
    final errore = _risposta({
      'detail': [
        {
          'type': 'value_error',
          'loc': ['body', 'password'],
          'msg': 'Value error, Password deve contenere almeno una lettera '
              'maiuscola',
          'input': 'ciao1234',
        },
      ],
    });
    expect(
      savyErrorMessage(errore, 'Registrazione non riuscita. Riprova.'),
      'Password deve contenere almeno una lettera maiuscola',
    );
  });

  test('senza nessun motivo leggibile resta il ripiego', () {
    expect(
      savyErrorMessage(_risposta({'detail': []}), 'Riprova.'),
      'Riprova.',
    );
    expect(savyErrorMessage(Exception('rete'), 'Riprova.'), 'Riprova.');
  });
}
