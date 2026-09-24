import 'dart:async';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_colors.dart';
import '../theme/savy_palette.dart';

/// Elementi comuni delle schermate di Savy.
///
/// Riproducono il linguaggio visivo delle schermate di riferimento: schede
/// bianche con bordo sottile e ombra larga, controlli segmentati su fondo
/// grigio, pillole per i filtri, un solo blu per le azioni.

/// Margine laterale di tutte le schermate.
const double kSavyGutter = 20;

/// Spazio da lasciare in fondo a una lista perché l'ultimo elemento non
/// finisca sotto la barra di navigazione flottante.
double savyBottomSpace(BuildContext context, [double extra = 24]) =>
    MediaQuery.paddingOf(context).bottom + extra;

/// Torna indietro, oppure alla schermata indicata se non c'è niente dietro:
/// capita quando la pagina è stata aperta dalla barra di navigazione.
void savyBack(BuildContext context, [String fallback = '/dashboard']) {
  final navigator = Navigator.of(context);
  if (navigator.canPop()) {
    navigator.pop();
    return;
  }
  GoRouter.maybeOf(context)?.go(fallback);
}

/// Il messaggio che il backend ha pensato per l'utente, invece
/// dell'eccezione tecnica.
String savyErrorMessage(Object errore,
    [String ripiego = 'Operazione non riuscita. Riprova.']) {
  if (errore is DioException) {
    final dati = errore.response?.data;
    if (dati is Map && dati['detail'] is String) {
      return dati['detail'] as String;
    }
    // Un modulo non valido, dalla forma predefinita di FastAPI: una lista
    // di errori. Il server ora la traduce in una frase, ma un backend non
    // ancora aggiornato la manda ancora così, e il motivo vero — «manca
    // una maiuscola» — va mostrato lo stesso invece del ripiego.
    if (dati is Map && dati['detail'] is List) {
      final primo = (dati['detail'] as List).whereType<Map>().firstOrNull;
      final testo = primo?['msg']?.toString().replaceFirst('Value error, ', '');
      if (testo != null && testo.isNotEmpty) return testo;
    }
  }
  final match =
      RegExp(r'"detail"\s*:\s*"([^"]+)"').firstMatch(errore.toString());
  return match?.group(1) ?? ripiego;
}

void savySnack(
  BuildContext context,
  String message, {
  bool error = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.negative : null,
        action: actionLabel != null && onAction != null
            ? SnackBarAction(label: actionLabel, onPressed: onAction)
            : null,
      ),
    );
}

/// La lista dei movimenti con solo quelli arrivati dalla banca o da un
/// estratto conto che l'utente non ha ancora guardato, qualunque sia il
/// loro giorno.
const kRottaArrivatiDiRecente = '/transactions?filtro=rivedere';

/// Chiede conferma prima di un'azione che non si annulla.
Future<bool> savyConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final risposta = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Annulla'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.negative)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return risposta ?? false;
}

// =============================================================================
// SFONDI E SUPERFICI
// =============================================================================

/// Sfondo della schermata con due aloni colorati in alto.
class SavyBackground extends StatelessWidget {
  final Widget child;
  final bool washes;

  const SavyBackground({super.key, required this.child, this.washes = true});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return ColoredBox(
      color: p.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (washes) ...[
            _Alone(center: const Alignment(-0.75, -1.05), color: p.wash1),
            _Alone(
                center: const Alignment(1.0, -0.8), color: p.wash2, size: 0.8),
          ],
          child,
        ],
      ),
    );
  }
}

class _Alone extends StatelessWidget {
  final Alignment center;
  final Color color;
  final double size;

  const _Alone({required this.center, required this.color, this.size = 1.0});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: center,
            radius: size,
            colors: [color, color.withValues(alpha: 0)],
            stops: const [0, 0.7],
          ),
        ),
      ),
    );
  }
}

/// Vetro smerigliato: sfoca quello che scorre dietro.
class SavyGlass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final Border? border;

  const SavyGlass({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.blur = 22,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.glass,
            // Un bordo su un lato solo non si può arrotondare: senza raggio
            // la decorazione accetta anche il filo inferiore delle testate.
            borderRadius:
                borderRadius == BorderRadius.zero ? null : borderRadius,
            border: border,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Scheda: superficie piena, bordo sottile, ombra larga.
class SavyCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Superficie traslucida invece che piena.
  final bool glass;
  final Color? color;
  final Gradient? gradient;
  final BoxBorder? border;
  final List<BoxShadow>? shadow;

  const SavyCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.onTap,
    this.onLongPress,
    this.glass = false,
    this.color,
    this.gradient,
    this.border,
    this.shadow,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final raggio = BorderRadius.circular(radius);

    Widget contenuto = Padding(padding: padding, child: child);
    if (onTap != null || onLongPress != null) {
      contenuto = InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: raggio,
        child: contenuto,
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: raggio,
        boxShadow: shadow ?? p.cardShadow,
      ),
      child: Material(
        color: gradient != null
            ? Colors.transparent
            : color ?? (glass ? p.glass : p.surface),
        shape: RoundedRectangleBorder(borderRadius: raggio),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: raggio,
            border: border ??
                (gradient != null ? null : Border.all(color: p.stroke)),
          ),
          child: contenuto,
        ),
      ),
    );
  }
}

/// Tessera colorata con un'icona o un'iniziale in bianco.
class SavyIconTile extends StatelessWidget {
  final IconData? icon;
  final String? text;
  final Color color;
  final Gradient? gradient;
  final double size;
  final double? radius;
  final double? iconSize;
  final Color foreground;

  const SavyIconTile({
    super.key,
    this.icon,
    this.text,
    this.color = AppColors.primary,
    this.gradient,
    this.size = 40,
    this.radius,
    this.iconSize,
    this.foreground = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: gradient == null ? color : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius ?? size * 0.32),
      ),
      child: icon != null
          ? Icon(icon, size: iconSize ?? size * 0.5, color: foreground)
          : Text(
              text ?? '',
              maxLines: 1,
              style: TextStyle(
                color: foreground,
                fontSize: size * 0.34,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
    );
  }
}

/// Il marchio di Savy: lo stesso simbolo e lo stesso blu notte dell'icona
/// dell'app, così chi la apre dalla Home ritrova ciò che ha appena toccato.
class SavyLogo extends StatelessWidget {
  final double size;

  const SavyLogo({super.key, this.size = 58});

  static const Color sfondoChiaro = Color(0xFF071B48);
  static const Color sfondoScuro = Color(0xFF030A24);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.17),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [sfondoChiaro, sfondoScuro],
        ),
        borderRadius: BorderRadius.circular(size * 0.345),
      ),
      child: Image.asset('assets/icon/simbolo.png', semanticLabel: 'Savy'),
    );
  }
}

/// Avatar rotondo con l'iniziale del nome.
class SavyAvatar extends StatelessWidget {
  final String name;
  final double size;

  const SavyAvatar({super.key, required this.name, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final iniziale = name.trim().isEmpty ? 'S' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.primaryAccent],
        ),
      ),
      child: Text(
        iniziale,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// =============================================================================
// INTESTAZIONI
// =============================================================================

/// Pulsante rotondo con bordo, per il ritorno e le azioni in intestazione.
class SavyCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  const SavyCircleButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size = 36,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final pulsante = Material(
      color: p.glass,
      shape: CircleBorder(side: BorderSide(color: p.stroke)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: size * 0.5, color: p.ink),
        ),
      ),
    );
    return tooltip == null
        ? pulsante
        : Tooltip(message: tooltip!, child: pulsante);
  }
}

/// Pillola blu per l'azione principale di un'intestazione: «+ Nuovo».
class SavyPillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const SavyPillButton({super.key, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: SavyPalette.glow(AppColors.primary),
      ),
      child: Material(
        color: AppColors.primary,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Intestazione delle schermate secondarie: freccia, titolo, azione.
class SavyTopBar extends StatelessWidget {
  final String title;
  final Widget? action;
  final VoidCallback? onBack;
  final String fallbackRoute;
  final bool showBack;

  const SavyTopBar({
    super.key,
    required this.title,
    this.action,
    this.onBack,
    this.fallbackRoute = '/dashboard',
    this.showBack = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 20, 0, 14),
      child: Row(
        children: [
          if (showBack) ...[
            SavyCircleButton(
              icon: Icons.chevron_left_rounded,
              tooltip: 'Indietro',
              onTap: onBack ?? () => savyBack(context, fallbackRoute),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: p.ink,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Titolo grande delle schermate principali, con sottotitolo.
class SavyLargeTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const SavyLargeTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 24, 0, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.8,
                    color: p.ink,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 13.5, color: p.ink2),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Etichetta maiuscola sopra un gruppo: «CONTI ATTIVI · 5».
class SavySectionLabel extends StatelessWidget {
  final String text;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final Widget? trailing;

  const SavySectionLabel(
    this.text, {
    super.key,
    this.color,
    this.padding = const EdgeInsets.fromLTRB(0, 24, 0, 10),
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: color ?? p.ink3,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Titolo di sezione con collegamento a destra: «I tuoi conti · Gestisci».
class SavySectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Un'azione in più, mostrata prima di quella principale.
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const SavySectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: p.ink,
            ),
          ),
        ),
        if (secondaryLabel != null) ...[
          SavyLink(label: secondaryLabel!, onTap: onSecondary),
          if (actionLabel != null) const SizedBox(width: 16),
        ],
        if (actionLabel != null) SavyLink(label: actionLabel!, onTap: onAction),
      ],
    );
  }
}

/// Collegamento testuale blu.
class SavyLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final double fontSize;

  const SavyLink({
    super.key,
    required this.label,
    this.onTap,
    this.color,
    this.fontSize = 13.5,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Text(
          label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            color: color ?? AppColors.primary,
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// CONTROLLI
// =============================================================================

class SavySegment<T> {
  final T value;
  final String label;

  /// Colore del testo quando la voce è scelta: rosso per «Uscita», verde
  /// per «Entrata». Senza, il testo resta del colore principale.
  final Color? selectedColor;

  const SavySegment(this.value, this.label, {this.selectedColor});
}

/// Controllo segmentato: voci su fondo grigio, quella scelta in rilievo.
class SavySegmented<T> extends StatelessWidget {
  final List<SavySegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double verticalPadding;

  const SavySegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.verticalPadding = 10,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.chip,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final s in segments)
            Expanded(
              child: Semantics(
                button: true,
                selected: s.value == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(s.value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    padding: EdgeInsets.symmetric(
                        vertical: verticalPadding, horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: s.value == value ? p.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: s.value == value
                          ? const [
                              BoxShadow(
                                color: Color(0x1F000000),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      s.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: s.value == value
                            ? (s.selectedColor ?? p.ink)
                            : p.ink2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Pillola di filtro con un quadratino colorato: il conto, la categoria.
class SavyFilterPill extends StatelessWidget {
  final String label;
  final Color? swatch;
  final Gradient? swatchGradient;
  final bool selected;
  final VoidCallback onTap;

  const SavyFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatch,
    this.swatchGradient,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final haQuadratino = swatch != null || swatchGradient != null;
    return Material(
      color: selected ? AppColors.primary.withValues(alpha: 0.13) : p.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.primary : p.stroke,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(haQuadratino ? 9 : 14, 8, 14, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (haQuadratino) ...[
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: swatchGradient == null ? swatch : null,
                    gradient: swatchGradient,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? AppColors.primary : p.ink2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Scelta a tessera: il tipo di conto, il conto di un movimento.
class SavyChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? swatch;
  final bool expand;

  const SavyChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatch,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Material(
      color:
          selected ? AppColors.primary.withValues(alpha: 0.12) : p.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? AppColors.primary : p.stroke,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding:
              EdgeInsets.symmetric(horizontal: 13, vertical: expand ? 12 : 9),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment:
                expand ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              if (swatch != null) ...[
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: swatch,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: selected ? AppColors.primary : p.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interruttore in stile iOS, verde quando è acceso.
class SavyToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SavyToggle({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return CupertinoSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: p.positive,
      inactiveTrackColor: p.chip,
    );
  }
}

/// Pulsante tratteggiato per aggiungere: «Aggiungi conto».
class SavyDashedButton extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// Icona sopra il testo, per le schede strette di una striscia orizzontale.
  final bool vertical;

  const SavyDashedButton({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.vertical = false,
  });

  @override
  Widget build(BuildContext context) {
    const blu = AppColors.primary;
    final raggio = BorderRadius.circular(20);
    final tessera = SavyIconTile(
      icon: Icons.add_rounded,
      size: vertical ? 34 : 38,
      radius: vertical ? 11 : 12,
      iconSize: 21,
    );
    // Nella scheda stretta della striscia i testi si accorciano invece di
    // sfondare: lo spazio in altezza è fisso.
    final testi = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: blu,
              fontSize: vertical ? 13.5 : 15,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
        ),
        if (subtitle != null)
          Flexible(
            child: Text(
              subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: blu.withValues(alpha: 0.8),
                fontSize: vertical ? 11 : 12,
              ),
            ),
          ),
      ],
    );

    return CustomPaint(
      foregroundPainter: const _BordoTratteggiato(color: blu, radius: 20),
      child: Material(
        color: blu.withValues(alpha: 0.09),
        borderRadius: raggio,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: vertical
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      tessera,
                      const SizedBox(height: 8),
                      Flexible(child: testi),
                    ],
                  )
                : Row(
                    children: [
                      tessera,
                      const SizedBox(width: 12),
                      Expanded(child: testi),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _BordoTratteggiato extends CustomPainter {
  final Color color;
  final double radius;

  const _BordoTratteggiato({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    const tratto = 7.0;
    const vuoto = 5.0;
    final pennello = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final percorso = Path()
      ..addRRect(RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(1),
        Radius.circular(radius - 1),
      ));
    for (final metrica in percorso.computeMetrics()) {
      var distanza = 0.0;
      while (distanza < metrica.length) {
        canvas.drawPath(
          metrica.extractPath(distanza, distanza + tratto),
          pennello,
        );
        distanza += tratto + vuoto;
      }
    }
  }

  @override
  bool shouldRepaint(_BordoTratteggiato old) =>
      old.color != color || old.radius != radius;
}

/// Pulsante principale a tutta larghezza.
class SavyPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final Color color;

  const SavyPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.color = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    final attivo = onPressed != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: attivo ? SavyPalette.glow(color, alpha: 0.32) : null,
      ),
      child: SizedBox(
        width: double.infinity,
        child: AbsorbPointer(
          absorbing: loading,
          child: FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              disabledBackgroundColor: color.withValues(alpha: 0.4),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.85),
              padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              textStyle: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
            child: loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
      ),
    );
  }
}

/// Barra di avanzamento arrotondata.
class SavyProgressBar extends StatelessWidget {
  final double value;
  final Color color;
  final double height;

  const SavyProgressBar({
    super.key,
    required this.value,
    required this.color,
    this.height = 7,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: height,
        color: p.chip,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.isNaN ? 0 : value.clamp(0.0, 1.0),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }
}

/// Etichetta a pillola: «Tra 2 giorni».
class SavyBadge extends StatelessWidget {
  final String text;
  final Color color;
  final bool filled;

  const SavyBadge({
    super.key,
    required this.text,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: filled ? Colors.white : color,
        ),
      ),
    );
  }
}

// =============================================================================
// MODULI
// =============================================================================

/// Etichetta maiuscola sopra un campo.
class SavyFieldLabel extends StatelessWidget {
  final String text;

  const SavyFieldLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: context.savy.ink3,
        ),
      ),
    );
  }
}

/// Gruppo di righe con etichetta a sinistra e valore a destra, come nei
/// moduli di iOS.
class SavyFieldGroup extends StatelessWidget {
  final List<Widget> children;
  final Color? fill;

  const SavyFieldGroup({super.key, required this.children, this.fill});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Container(
      decoration: BoxDecoration(
        color: fill ?? p.background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.stroke),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: p.stroke),
            children[i],
          ],
        ],
      ),
    );
  }
}

class SavyFieldRow extends StatelessWidget {
  final String label;
  final Widget child;
  final double labelWidth;
  final VoidCallback? onTap;

  const SavyFieldRow({
    super.key,
    required this.label,
    required this.child,
    this.labelWidth = 92,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final riga = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(label, style: TextStyle(fontSize: 13.5, color: p.ink3)),
          ),
          const SizedBox(width: 10),
          Expanded(child: child),
        ],
      ),
    );
    return onTap == null ? riga : InkWell(onTap: onTap, child: riga);
  }
}

/// Decorazione per un campo senza cornice, dentro una riga di modulo.
InputDecoration savyBareInput(BuildContext context, {String? hint}) {
  return InputDecoration(
    isCollapsed: true,
    filled: false,
    hintText: hint,
    hintStyle: TextStyle(color: context.savy.ink3),
    contentPadding: EdgeInsets.zero,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
  );
}

// =============================================================================
// FOGLI DAL BASSO
// =============================================================================

/// Apre un foglio dal basso sopra la barra di navigazione.
Future<T?> showSavySheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool scrollable = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => SavySheetFrame(
      scrollable: scrollable,
      child: Builder(builder: builder),
    ),
  );
}

class SavySheetFrame extends StatelessWidget {
  final Widget child;
  final bool scrollable;

  const SavySheetFrame(
      {super.key, required this.child, this.scrollable = true});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final mq = MediaQuery.of(context);
    const margini = EdgeInsets.fromLTRB(20, 0, 20, 24);

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: mq.size.height * 0.92),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: p.stroke),
          boxShadow: const [
            BoxShadow(
              color: Color(0x4D000000),
              blurRadius: 60,
              offset: Offset(0, -20),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 14),
                child: Container(
                  width: 38,
                  height: 5,
                  decoration: BoxDecoration(
                    color: p.chip,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Flexible(
                child: scrollable
                    ? SingleChildScrollView(padding: margini, child: child)
                    : Padding(padding: margini, child: child),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Titolo di un foglio con il pulsante di chiusura.
class SavySheetHeader extends StatelessWidget {
  final String title;

  const SavySheetHeader({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: p.ink,
              ),
            ),
          ),
          Material(
            color: p.chip,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              child: SizedBox(
                width: 30,
                height: 30,
                child: Icon(Icons.close_rounded, size: 17, color: p.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Voce di un menu d'azioni in un foglio.
class SavySheetAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const SavySheetAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final tinta = color ?? p.ink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: tinta, size: 22),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tinta,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// STATI
// =============================================================================

class SavyEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const SavyEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SavyIconTile(
            icon: icon,
            size: 64,
            radius: 22,
            iconSize: 30,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primary, AppColors.primaryAccent],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.5, color: p.ink2),
          ),
          if (action != null) ...[
            const SizedBox(height: 20),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Errore di caricamento che riprova da solo.
///
/// Il backend gratuito si addormenta dopo un quarto d'ora e impiega fino
/// a un minuto a ripartire: la prima richiesta va in timeout. Invece di
/// dire «non connesso» e aspettare un tocco, si ritenta ogni pochi secondi
/// spiegando cosa sta succedendo; il pulsante resta per chi ha fretta.
class SavyErrorState extends StatefulWidget {
  final String message;
  final VoidCallback onRetry;
  final bool autoRetry;

  const SavyErrorState({
    super.key,
    required this.onRetry,
    this.message = 'Non riesco a caricare i dati. Controlla la connessione.',
    this.autoRetry = true,
  });

  @override
  State<SavyErrorState> createState() => _SavyErrorStateState();
}

class _SavyErrorStateState extends State<SavyErrorState> {
  static const _intervallo = Duration(seconds: 6);
  static const _tentativiMassimi = 12;
  Timer? _timer;
  int _tentativi = 0;

  @override
  void initState() {
    super.initState();
    if (widget.autoRetry) {
      _timer = Timer.periodic(_intervallo, (_) {
        if (++_tentativi > _tentativiMassimi) {
          _timer?.cancel();
          if (mounted) setState(() {});
          return;
        }
        widget.onRetry();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final inAttesa = widget.autoRetry && _tentativi <= _tentativiMassimi;
    return Center(
      child: SavyEmptyState(
        icon: inAttesa ? Icons.hourglass_top_rounded : Icons.cloud_off_rounded,
        title: inAttesa ? 'Un attimo…' : 'Qualcosa non va',
        message: inAttesa
            ? 'Il server si sta svegliando: dopo un po\' di inattività '
                'impiega fino a un minuto. Riprovo da solo.'
            : widget.message,
        action: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (inAttesa) ...[
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
              const SizedBox(height: 14),
            ],
            SizedBox(
              width: 180,
              child: SavyPrimaryButton(
                label: 'Riprova ora',
                onPressed: widget.onRetry,
                color: inAttesa ? p.ink3 : AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SavyLoading extends StatelessWidget {
  const SavyLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(40),
        child: CircularProgressIndicator(strokeWidth: 2.5),
      ),
    );
  }
}
