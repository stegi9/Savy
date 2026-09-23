import 'package:flutter/material.dart';

import '../services/haptic_service.dart';
import '../theme/savy_palette.dart';
import 'savy_widgets.dart';

/// Una voce da mettere in ordine: un conto, una categoria.
class SavyReorderItem {
  final String id;
  final String label;
  final IconData icon;
  final Color color;

  const SavyReorderItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.color,
  });
}

/// Apre un foglio in cui trascinare le voci nell'ordine voluto.
///
/// Restituisce gli id nel nuovo ordine, oppure null se l'utente chiude
/// senza salvare o non ha spostato niente.
Future<List<String>?> showSavyReorderSheet(
  BuildContext context, {
  required String title,
  required List<SavyReorderItem> items,
}) {
  return showSavySheet<List<String>>(
    context,
    scrollable: false,
    builder: (_) => _FoglioOrdine(title: title, items: items),
  );
}

class _FoglioOrdine extends StatefulWidget {
  final String title;
  final List<SavyReorderItem> items;

  const _FoglioOrdine({required this.title, required this.items});

  @override
  State<_FoglioOrdine> createState() => _FoglioOrdineState();
}

class _FoglioOrdineState extends State<_FoglioOrdine> {
  late final List<SavyReorderItem> _voci = [...widget.items];

  bool get _cambiato {
    for (var i = 0; i < _voci.length; i++) {
      if (_voci[i].id != widget.items[i].id) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SavySheetHeader(title: widget.title),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            'Tieni premuto e trascina per cambiare posizione.',
            style: TextStyle(fontSize: 13, color: p.ink3),
          ),
        ),
        Flexible(
          child: ReorderableListView.builder(
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            itemCount: _voci.length,
            onReorderStart: (_) => HapticService.selectionClick(),
            onReorder: (da, a) => setState(() {
              // Con lo spostamento verso il basso l'indice di arrivo conta
              // ancora la voce che si sta togliendo.
              if (a > da) a -= 1;
              _voci.insert(a, _voci.removeAt(da));
            }),
            proxyDecorator: (child, _, __) =>
                Material(color: Colors.transparent, child: child),
            itemBuilder: (context, i) {
              final v = _voci[i];
              return ReorderableDelayedDragStartListener(
                key: ValueKey(v.id),
                index: i,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SavyCard(
                    padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                    child: Row(
                      children: [
                        SavyIconTile(
                          icon: v.icon,
                          color: v.color,
                          size: 34,
                          radius: 11,
                          iconSize: 17,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            v.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ),
                        // La maniglia sposta subito, senza la pressione
                        // prolungata che serve sul resto della riga.
                        ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child:
                                Icon(Icons.drag_handle_rounded, color: p.ink3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        SavyPrimaryButton(
          label: 'Salva ordine',
          onPressed: _cambiato
              ? () => Navigator.pop(context, [for (final v in _voci) v.id])
              : null,
        ),
      ],
    );
  }
}
