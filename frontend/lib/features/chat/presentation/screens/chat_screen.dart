import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
// Il client viene dal provider globale: qui ne esisteva una seconda
// definizione con lo stesso nome, che ombreggiava quella condivisa e
// puntava a un indirizzo cablato.
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

// Provider for chat messages
final chatMessagesProvider = StateProvider<List<ChatMessage>>((ref) => []);

// Provider for loading state
final chatLoadingProvider = StateProvider<bool>((ref) => false);

class ChatMessage {
  final String content;
  final bool isUser;
  final String? decision; // affordable, caution, not_affordable
  final DateTime timestamp;

  /// Un messaggio d'errore dell'app, non una risposta del coach: non va
  /// rimandato al server come parte della conversazione.
  final bool isError;

  ChatMessage({
    required this.content,
    required this.isUser,
    this.decision,
    this.isError = false,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

/// Quanti messaggi precedenti accompagnano una domanda.
const _messaggiDiContesto = 12;

const _gradienteCoach = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [AppColors.primaryAccent, AppColors.primary],
);

/// Chat con il coach finanziario.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendMessage([String? testo]) async {
    final message = (testo ?? _messageController.text).trim();
    if (message.isEmpty || ref.read(chatLoadingProvider)) return;

    final precedenti = ref
        .read(chatMessagesProvider)
        .where((m) => !m.isError)
        .map((m) => {
              'role': m.isUser ? 'user' : 'assistant',
              // Il server accetta fino a 4000 caratteri per messaggio.
              'content': m.content.length > 3000
                  ? m.content.substring(0, 3000)
                  : m.content,
            })
        .toList();
    final contesto = precedenti.length > _messaggiDiContesto
        ? precedenti.sublist(precedenti.length - _messaggiDiContesto)
        : precedenti;

    ref.read(chatMessagesProvider.notifier).update((state) => [
          ...state,
          ChatMessage(content: message, isUser: true),
        ]);

    _messageController.clear();
    _scrollToBottom();

    ref.read(chatLoadingProvider.notifier).state = true;

    try {
      final response = await ref.read(apiClientProvider).sendChatMessage(
            message,
            history: contesto,
          );

      ref.read(chatMessagesProvider.notifier).update((state) => [
            ...state,
            ChatMessage(
              content: response['reasoning'] ?? 'Nessuna risposta disponibile',
              isUser: false,
              decision: response['decision'],
            ),
          ]);
    } catch (e) {
      ref.read(chatMessagesProvider.notifier).update((state) => [
            ...state,
            ChatMessage(
              content: savyErrorMessage(
                e,
                'Non riesco a raggiungere il coach in questo momento. Riprova '
                'tra poco.',
              ),
              isUser: false,
              isError: true,
            ),
          ]);
    } finally {
      ref.read(chatLoadingProvider.notifier).state = false;
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final messages = ref.watch(chatMessagesProvider);
    final isLoading = ref.watch(chatLoadingProvider);
    final conti = ref.watch(activeAccountsProvider).length;
    final top = MediaQuery.paddingOf(context).top;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          color: p.background,
          gradient: RadialGradient(
            center: const Alignment(0, -1.1),
            radius: 1.1,
            colors: [
              AppColors.primaryAccent.withValues(alpha: 0.18),
              p.background,
            ],
            stops: const [0, 0.7],
          ),
        ),
        child: Column(
          children: [
            SavyGlass(
              border: Border(bottom: BorderSide(color: p.stroke)),
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, top + 14, 20, 14),
                child: Row(
                  children: [
                    const SavyIconTile(
                      icon: Icons.auto_awesome_rounded,
                      gradient: _gradienteCoach,
                      size: 40,
                      radius: 14,
                      iconSize: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Coach Savy',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          Text(
                            isLoading
                                ? 'sta pensando…'
                                : conti > 0
                                    ? 'collegato ai tuoi $conti ${conti == 1 ? 'conto' : 'conti'}'
                                    : 'il tuo coach finanziario',
                            style: TextStyle(fontSize: 12, color: p.ink2),
                          ),
                        ],
                      ),
                    ),
                    if (messages.isNotEmpty)
                      Material(
                        color: p.surface,
                        shape: StadiumBorder(side: BorderSide(color: p.stroke)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: isLoading
                              ? null
                              : () => ref
                                  .read(chatMessagesProvider.notifier)
                                  .state = [],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            child: Text(
                              'Nuova chat',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: p.ink2,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: messages.isEmpty
                  ? _Benvenuto(onSuggerimento: _sendMessage)
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                      itemCount: messages.length + (isLoading ? 1 : 0),
                      itemBuilder: (context, index) => index < messages.length
                          ? _MessageBubble(message: messages[index])
                          : const _StaPensando(),
                    ),
            ),
            SavyGlass(
              border: Border(top: BorderSide(color: p.stroke)),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: (_) => _sendMessage(),
                        style: TextStyle(fontSize: 15, color: p.ink),
                        decoration: InputDecoration(
                          hintText: 'Scrivi al coach…',
                          fillColor: p.surface,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 13),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide(color: p.stroke),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide(color: p.stroke),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: const BorderSide(
                                color: AppColors.primary, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow:
                            SavyPalette.glow(AppColors.primary, alpha: 0.34),
                      ),
                      child: Material(
                        color: AppColors.primary,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: isLoading ? null : _sendMessage,
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              Icons.arrow_upward_rounded,
                              color: Colors.white,
                              size: 20,
                              semanticLabel: 'Invia',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Benvenuto extends StatelessWidget {
  final ValueChanged<String> onSuggerimento;

  const _Benvenuto({required this.onSuggerimento});

  static const _stili = [
    (Icons.restaurant_rounded, Color(0xFFFE77A6)),
    (Icons.flight_rounded, Color(0xFF08B7C3)),
    (Icons.priority_high_rounded, Color(0xFFAA5F04)),
    (Icons.trending_up_rounded, Color(0xFF068559)),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final suggerimenti = [
      AppStrings.get('coachSuggest1'),
      AppStrings.get('coachSuggest2'),
      AppStrings.get('coachSuggest3'),
      AppStrings.get('coachSuggest4'),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 20),
      children: [
        Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: SavyPalette.glow(AppColors.primaryAccent, alpha: 0.34),
            ),
            child: const SavyIconTile(
              icon: Icons.auto_awesome_rounded,
              gradient: _gradienteCoach,
              size: 64,
              radius: 22,
              iconSize: 30,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          AppStrings.get('coachEmptyTitle'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.45,
            color: p.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          AppStrings.get('coachEmptySubtitle'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, height: 1.5, color: p.ink2),
        ),
        const SizedBox(height: 22),
        for (var i = 0; i < suggerimenti.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SavyCard(
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
              onTap: () => onSuggerimento(suggerimenti[i]),
              child: Row(
                children: [
                  SavyIconTile(
                    icon: _stili[i % _stili.length].$1,
                    color: _stili[i % _stili.length].$2,
                    size: 30,
                    radius: 10,
                    iconSize: 16,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      suggerimenti[i],
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        color: p.ink,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 20, color: p.ink3),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;

  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final utente = message.isUser;
    const r = Radius.circular(20);
    const piccolo = Radius.circular(6);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: utente ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.82,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            decoration: BoxDecoration(
              color: utente ? AppColors.primary : p.surface,
              borderRadius: BorderRadius.only(
                topLeft: r,
                topRight: r,
                bottomLeft: utente ? r : piccolo,
                bottomRight: utente ? piccolo : r,
              ),
              border: utente ? null : Border.all(color: p.stroke),
              boxShadow: utente
                  ? SavyPalette.glow(AppColors.primary, alpha: 0.28)
                  : p.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.decision != null) ...[
                  _DecisionBadge(decision: message.decision!),
                  const SizedBox(height: 8),
                ],
                SelectableText(
                  message.content,
                  style: TextStyle(
                    color: utente ? Colors.white : p.ink,
                    fontSize: 14.5,
                    height: 1.48,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tre puntini che pulsano mentre il coach prepara la risposta.
class _StaPensando extends StatefulWidget {
  const _StaPensando();

  @override
  State<_StaPensando> createState() => _StaPensandoState();
}

class _StaPensandoState extends State<_StaPensando>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomRight: Radius.circular(20),
            bottomLeft: Radius.circular(6),
          ),
          border: Border.all(color: p.stroke),
          boxShadow: p.cardShadow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.only(right: 5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.ink3.withValues(
                          alpha: 0.35 +
                              0.65 *
                                  (0.5 +
                                      0.5 *
                                          math.sin(2 *
                                              math.pi *
                                              (_controller.value - i * 0.16))),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                AppStrings.get('coachThinking'),
                style: TextStyle(fontSize: 12.5, color: p.ink3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DecisionBadge extends StatelessWidget {
  final String decision;

  const _DecisionBadge({required this.decision});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final (colore, chiave) = switch (decision.toLowerCase()) {
      'affordable' => (p.positive, 'decisionAffordable'),
      'caution' => (p.warn, 'decisionCaution'),
      'not_affordable' => (p.negative, 'decisionNotAffordable'),
      _ => (p.ink3, 'decisionAnalysis'),
    };
    return SavyBadge(text: AppStrings.get(chiave), color: colore);
  }
}
