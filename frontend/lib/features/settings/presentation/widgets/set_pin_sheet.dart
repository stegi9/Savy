import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/services/app_lock_service.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/widgets/lock_gate.dart';
import '../../../../core/widgets/savy_widgets.dart';

/// Chiede un PIN due volte e lo restituisce, oppure null se si annulla.
class SetPinSheet extends StatefulWidget {
  const SetPinSheet({super.key});

  @override
  State<SetPinSheet> createState() => _SetPinSheetState();
}

class _SetPinSheetState extends State<SetPinSheet> {
  String _primo = '';
  String _corrente = '';
  bool _errore = false;

  bool get _conferma => _primo.isNotEmpty;

  void _tasto(String t) {
    HapticFeedback.selectionClick();
    setState(() {
      _errore = false;
      if (t == '⌫') {
        if (_corrente.isNotEmpty) {
          _corrente = _corrente.substring(0, _corrente.length - 1);
        }
        return;
      }
      if (_corrente.length >= AppLockService.pinLength) return;
      _corrente += t;
      if (_corrente.length < AppLockService.pinLength) return;

      if (!_conferma) {
        _primo = _corrente;
        _corrente = '';
      } else if (_corrente == _primo) {
        Navigator.pop(context, _primo);
      } else {
        // Non coincidono: si ricomincia dal primo inserimento.
        _errore = true;
        _primo = '';
        _corrente = '';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SavySheetHeader(title: _conferma ? 'Ripeti il PIN' : 'Scegli un PIN'),
        Text(
          _errore
              ? 'I due PIN non coincidono. Ricomincia.'
              : _conferma
                  ? 'Scrivilo una seconda volta per conferma.'
                  : 'Quattro cifre. Ti verrà chiesto quando apri Savy e '
                      'quando torni dopo un po\' di tempo.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: _errore ? p.negative : p.ink2,
          ),
        ),
        const SizedBox(height: 22),
        PinDots(filled: _corrente.length, error: _errore),
        const SizedBox(height: 26),
        Center(
          child: SizedBox(
            width: 290,
            child: PinKeypad(onKey: _tasto),
          ),
        ),
      ],
    );
  }
}
