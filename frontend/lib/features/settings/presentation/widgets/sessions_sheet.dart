import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';

final sessionsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  return ref.read(apiClientProvider).getSessions();
});

/// I dispositivi collegati all'account, con la possibilità di scollegarne
/// uno solo: il telefono perso, il computer di un amico.
class SessionsSheet extends ConsumerWidget {
  const SessionsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final sessioni = ref.watch(sessionsProvider);

    Future<void> revoca(Map<String, dynamic> s) async {
      try {
        await ref.read(apiClientProvider).revokeSession(s['id'].toString());
        ref.invalidate(sessionsProvider);
      } catch (e) {
        if (context.mounted) {
          savySnack(context, savyErrorMessage(e), error: true);
        }
      }
    }

    Future<void> revocaAltre() async {
      final conferma = await savyConfirm(
        context,
        title: 'Scollegare gli altri dispositivi?',
        message: 'Su ognuno bisognerà accedere di nuovo con email e '
            'password. Questo dispositivo resta collegato.',
        confirmLabel: 'Scollega',
        destructive: true,
      );
      if (!conferma) return;
      try {
        await ref.read(apiClientProvider).revokeOtherSessions();
        ref.invalidate(sessionsProvider);
      } catch (e) {
        if (context.mounted) {
          savySnack(context, savyErrorMessage(e), error: true);
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Dispositivi collegati'),
        ...sessioni.when(
          loading: () => const [SavyLoading()],
          error: (_, __) => [
            SavyErrorState(onRetry: () => ref.invalidate(sessionsProvider)),
          ],
          data: (elenco) => [
            for (var i = 0; i < elenco.length; i++) ...[
              if (i > 0) Divider(height: 1, color: p.stroke),
              _RigaSessione(
                sessione: elenco[i],
                onRevoca: elenco[i]['current'] == true
                    ? null
                    : () => revoca(elenco[i]),
              ),
            ],
            if (elenco.where((s) => s['current'] != true).isNotEmpty) ...[
              const SizedBox(height: 14),
              SavyPrimaryButton(
                label: 'Scollega tutti gli altri',
                color: p.negative,
                onPressed: revocaAltre,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _RigaSessione extends StatelessWidget {
  final Map<String, dynamic> sessione;
  final VoidCallback? onRevoca;

  const _RigaSessione({required this.sessione, required this.onRevoca});

  static IconData _icona(String? nome) {
    switch (nome) {
      case 'Android':
      case 'iPhone':
        return Icons.smartphone_rounded;
      case 'Web':
        return Icons.language_rounded;
      case 'Mac':
      case 'Windows':
        return Icons.laptop_rounded;
      default:
        return Icons.devices_other_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final corrente = sessione['current'] == true;
    final nome = sessione['device_name']?.toString() ?? 'Dispositivo';
    final da = DateTime.tryParse(sessione['created_at']?.toString() ?? '');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SavyIconTile(
            icon: _icona(sessione['device_name']?.toString()),
            color: corrente ? AppColors.primary : p.ink3,
            size: 38,
            radius: 12,
            iconSize: 19,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  corrente ? '$nome · questo dispositivo' : nome,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                Text(
                  da == null
                      ? 'Collegato'
                      : 'Collegato il ${Fmt.dayMonth(da.toLocal())} ${da.year}',
                  style: TextStyle(fontSize: 12.5, color: p.ink3),
                ),
              ],
            ),
          ),
          if (onRevoca != null)
            SavyLink(label: 'Scollega', color: p.negative, onTap: onRevoca),
        ],
      ),
    );
  }
}
