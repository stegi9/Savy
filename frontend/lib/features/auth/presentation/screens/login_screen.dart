import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/providers/preferences_provider.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/form_validators.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../widgets/accesso_google.dart';

/// Accesso e registrazione nella stessa pagina.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confermaController = TextEditingController();
  final _nameController = TextEditingController();
  bool _isLoading = false;
  bool _isRegisterMode = false;
  bool _passwordVisibile = false;

  /// Vero dopo un accesso rifiutato: fa comparire il suggerimento su
  /// Google. Il server non può dirlo — rivelerebbe a chiunque provi un
  /// indirizzo se quell'account esiste — quindi lo dice l'app, a chi ha
  /// appena sbagliato, senza sapere nulla dell'account.
  bool _passwordRifiutata = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confermaController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_emailController.text.isEmpty || _passwordController.text.isEmpty) {
      savySnack(context, 'Compila tutti i campi', error: true);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final response = await ref.read(apiClientProvider).login(
            _emailController.text.trim(),
            _passwordController.text,
          );

      final token = response['access_token'] as String;
      final userId = response['user_id'] as String? ?? '';
      final refreshToken = response['refresh_token'] as String?;

      // Aggiorna lo stato di autenticazione, che salva anche i token.
      await ref
          .read(authStateProvider.notifier)
          .login(token, userId, refreshToken: refreshToken);

      ref.invalidate(dashboardDataProvider);

      if (mounted) context.go('/dashboard');
    } catch (e) {
      if (mounted) {
        setState(() => _passwordRifiutata = true);
        savySnack(context, 'Email o password errati', error: true);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Entra con la sessione che il server ha emesso dopo Google.
  Future<void> _entraConGoogle(Map<String, dynamic> sessione) async {
    final nuovo = sessione['new_user'] == true;
    if (nuovo) await ref.read(primiPassiProvider.notifier).daMostrare();
    await ref.read(authStateProvider.notifier).login(
          sessione['access_token'] as String,
          sessione['user_id'] as String? ?? '',
          refreshToken: sessione['refresh_token'] as String?,
        );
    ref.invalidate(dashboardDataProvider);
    if (mounted) context.go(nuovo ? '/benvenuto' : '/dashboard');
  }

  Future<void> _register() async {
    if (_emailController.text.isEmpty ||
        _passwordController.text.isEmpty ||
        _nameController.text.isEmpty) {
      savySnack(context, 'Compila tutti i campi', error: true);
      return;
    }
    // Gli stessi requisiti del server, controllati prima di inviare:
    // prima l'app chiedeva sei caratteri e il server ne voleva otto, con
    // maiuscola, numero e simbolo, e l'utente scopriva il resto solo da
    // un «Registrazione non riuscita» che non diceva perché.
    final problema = FormValidators.password(_passwordController.text);
    if (problema != null) {
      savySnack(context, problema, error: true);
      return;
    }
    if (_passwordController.text != _confermaController.text) {
      savySnack(context, 'Le due password non coincidono', error: true);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final response = await ref.read(apiClientProvider).register(
            _emailController.text.trim(),
            _passwordController.text,
            _nameController.text.trim(),
          );

      final token = response['access_token'] as String;
      final userId = response['user_id'] as String? ?? '';
      final refreshToken = response['refresh_token'] as String?;

      await ref.read(primiPassiProvider.notifier).daMostrare();
      await ref
          .read(authStateProvider.notifier)
          .login(token, userId, refreshToken: refreshToken);

      if (mounted) savySnack(context, 'Account creato con successo!');
      // Lascia il tempo di leggere il messaggio prima di cambiare schermata.
      await Future.delayed(const Duration(milliseconds: 500));
      if (mounted) {
        ref.invalidate(dashboardDataProvider);
        context.go('/benvenuto');
      }
    } catch (e) {
      if (mounted) {
        savySnack(
          context,
          savyErrorMessage(e, 'Registrazione non riuscita. Riprova.'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _cambiaModo(bool registrazione) {
    if (_isRegisterMode == registrazione) return;
    setState(() {
      _isRegisterMode = registrazione;
      _passwordRifiutata = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final invio = _isRegisterMode ? _register : _login;

    return Scaffold(
      body: SavyBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: LayoutBuilder(
                builder: (context, vincoli) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: vincoli.maxHeight),
                    child: IntrinsicHeight(
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 40),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: SavyPalette.glow(
                                      SavyLogo.sfondoChiaro,
                                      alpha: 0.35),
                                ),
                                child: const SavyLogo(),
                              ),
                            ),
                            const SizedBox(height: 22),
                            Text(
                              _isRegisterMode
                                  ? 'Crea il tuo account Savy'
                                  : 'Ciao di nuovo',
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -1.05,
                                height: 1.1,
                                color: p.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _isRegisterMode
                                  ? 'Bastano trenta secondi: i conti li '
                                      'aggiungi dopo, con calma.'
                                  : 'Accedi per ritrovare i tuoi conti, i '
                                      'budget e il coach.',
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.5,
                                color: p.ink2,
                              ),
                            ),
                            const SizedBox(height: 26),
                            SavySegmented<bool>(
                              value: _isRegisterMode,
                              verticalPadding: 12,
                              segments: const [
                                SavySegment(false, 'Accedi'),
                                SavySegment(true, 'Registrati'),
                              ],
                              onChanged: _cambiaModo,
                            ),
                            const SizedBox(height: 20),
                            SavyCard(
                              glass: true,
                              radius: 24,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 4),
                              child: Column(
                                children: [
                                  if (_isRegisterMode) ...[
                                    _campo(
                                      etichetta: 'Nome',
                                      controller: _nameController,
                                      hint: 'Nome e cognome',
                                      autofill: const [AutofillHints.name],
                                      maiuscole: true,
                                    ),
                                    Divider(height: 1, color: p.stroke),
                                  ],
                                  _campo(
                                    etichetta: 'Email',
                                    controller: _emailController,
                                    hint: 'nome@esempio.it',
                                    tastiera: TextInputType.emailAddress,
                                    autofill: const [AutofillHints.email],
                                  ),
                                  Divider(height: 1, color: p.stroke),
                                  _campo(
                                    etichetta: 'Password',
                                    controller: _passwordController,
                                    hint: '••••••••',
                                    password: true,
                                    autofill: [
                                      _isRegisterMode
                                          ? AutofillHints.newPassword
                                          : AutofillHints.password,
                                    ],
                                    azione: _isRegisterMode
                                        ? TextInputAction.next
                                        : TextInputAction.done,
                                    onInvio: _isRegisterMode ? null : invio,
                                    coda: IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: _passwordVisibile
                                          ? 'Nascondi password'
                                          : 'Mostra password',
                                      onPressed: () => setState(() =>
                                          _passwordVisibile =
                                              !_passwordVisibile),
                                      icon: Icon(
                                        _passwordVisibile
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        size: 19,
                                        color: p.ink3,
                                      ),
                                    ),
                                  ),
                                  if (_isRegisterMode) ...[
                                    Divider(height: 1, color: p.stroke),
                                    _campo(
                                      etichetta: 'Conferma',
                                      controller: _confermaController,
                                      hint: '••••••••',
                                      password: true,
                                      autofill: const [
                                        AutofillHints.newPassword
                                      ],
                                      azione: TextInputAction.done,
                                      onInvio: invio,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            // Solo in accesso: chi si sta registrando non ha
                            // ancora una password da recuperare.
                            if (!_isRegisterMode)
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: SavyLink(
                                    label: 'Password dimenticata?',
                                    onTap: _isLoading
                                        ? null
                                        : () => context.push('/reset-password'),
                                  ),
                                ),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.fromLTRB(2, 14, 2, 0),
                                child: Text(
                                  'La password deve avere almeno 8 caratteri, '
                                  'con una maiuscola, una minuscola, un '
                                  'numero e un simbolo. Creando l\'account '
                                  'accetti i Termini di servizio e '
                                  'l\'Informativa privacy.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.5,
                                    color: p.ink3,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 20),
                            SavyPrimaryButton(
                              label:
                                  _isRegisterMode ? 'Crea account' : 'Accedi',
                              loading: _isLoading,
                              onPressed: invio,
                            ),
                            if (_passwordRifiutata && !_isRegisterMode)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                  'Se avevi creato l\'account con Google, '
                                  'entra da qui sotto: quella volta non hai '
                                  'scelto nessuna password.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.45,
                                      color: p.ink3),
                                ),
                              ),
                            PulsanteGoogle(
                              disabilitato: _isLoading,
                              onAccesso: _entraConGoogle,
                            ),
                            const Spacer(),
                            Padding(
                              padding:
                                  const EdgeInsets.only(top: 32, bottom: 24),
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    _isRegisterMode
                                        ? 'Hai già un account?'
                                        : 'Non hai ancora un account?',
                                    style: TextStyle(
                                        fontSize: 13.5, color: p.ink2),
                                  ),
                                  SavyLink(
                                    label: _isRegisterMode
                                        ? 'Accedi'
                                        : 'Registrati',
                                    onTap: () => _cambiaModo(!_isRegisterMode),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _campo({
    required String etichetta,
    required TextEditingController controller,
    String? hint,
    bool password = false,
    bool maiuscole = false,
    TextInputType? tastiera,
    Iterable<String>? autofill,
    TextInputAction azione = TextInputAction.next,
    VoidCallback? onInvio,
    Widget? coda,
  }) {
    final p = context.savy;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              etichetta,
              style: TextStyle(fontSize: 13.5, color: p.ink3),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: password && !_passwordVisibile,
              keyboardType: tastiera,
              autofillHints: autofill,
              textInputAction: azione,
              textCapitalization: maiuscole
                  ? TextCapitalization.words
                  : TextCapitalization.none,
              autocorrect: !password && tastiera != TextInputType.emailAddress,
              enableSuggestions: !password,
              onSubmitted: onInvio == null ? null : (_) => onInvio(),
              style: TextStyle(fontSize: 15.5, color: p.ink),
              decoration: savyBareInput(context, hint: hint),
            ),
          ),
          if (coda != null) coda,
        ],
      ),
    );
  }
}
