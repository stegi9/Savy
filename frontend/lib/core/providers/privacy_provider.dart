import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/formatters.dart';
import 'preferences_provider.dart';

/// Importi nascosti: saldi, movimenti e report mostrano «••••» al posto
/// delle cifre. Per quando si apre l'app sul tram, o con qualcuno accanto.
///
/// Il valore finisce anche in [Fmt.hideAmounts], così ogni importo passa
/// da un solo punto; le schermate che mostrano cifre osservano questo
/// provider per ricostruirsi quando cambia.
final privacyProvider = NotifierProvider<PrivacyNotifier, bool>(
  PrivacyNotifier.new,
);

class PrivacyNotifier extends Notifier<bool> {
  static const _chiave = 'hide_amounts';

  @override
  bool build() {
    final nascosti =
        ref.watch(sharedPreferencesProvider).getBool(_chiave) ?? false;
    Fmt.hideAmounts = nascosti;
    return nascosti;
  }

  Future<void> toggle() => set(!state);

  Future<void> set(bool nascosti) async {
    Fmt.hideAmounts = nascosti;
    state = nascosti;
    await ref.read(sharedPreferencesProvider).setBool(_chiave, nascosti);
  }
}
