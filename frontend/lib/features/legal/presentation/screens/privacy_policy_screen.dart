import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';

class PrivacyPolicyScreen extends ConsumerWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy Policy'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Privacy Policy di Savy',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ultimo aggiornamento: 31 Gennaio 2026',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 24),
            _buildSection(
              context,
              '1. Raccolta dei Dati',
              'Savy raccoglie i seguenti dati personali:\n\n'
                  '• Email e nome completo per la creazione dell\'account\n'
                  '• Informazioni finanziarie (transazioni, categorie, bollette)\n'
                  '• Dati di utilizzo dell\'app per migliorare il servizio\n'
                  '• Token FCM per notifiche push (opzionale)',
            ),
            _buildSection(
              context,
              '2. Utilizzo dei Dati',
              'I tuoi dati vengono utilizzati per:\n\n'
                  '• Fornire e migliorare i servizi di Savy\n'
                  '• Analizzare le tue abitudini finanziarie tramite AI\n'
                  '• Inviarti notifiche personalizzate (se abilitate)\n'
                  '• Comunicazioni importanti sul servizio',
            ),
            _buildSection(
              context,
              '3. Condivisione dei Dati',
              'Savy NON vende i tuoi dati a terze parti. Condividiamo dati solo con:\n\n'
                  '• Google Gemini AI per analisi finanziaria (dati anonimizzati)\n'
                  '• Firebase per notifiche push\n'
                  '• Provider di servizi tecnici necessari al funzionamento',
            ),
            _buildSection(
              context,
              '4. Sicurezza',
              'Implementiamo misure di sicurezza rigorose:\n\n'
                  '• Crittografia dei dati in transito (HTTPS/TLS)\n'
                  '• Password hashate con Argon2\n'
                  '• Autenticazione biometrica opzionale\n'
                  '• Accesso limitato ai dati da parte del personale',
            ),
            _buildSection(
              context,
              '5. I Tuoi Diritti (GDPR)',
              'Hai il diritto di:\n\n'
                  '• Accedere ai tuoi dati personali\n'
                  '• Richiedere la correzione di dati inesatti\n'
                  '• Richiedere la cancellazione del tuo account\n'
                  '• Esportare i tuoi dati in formato leggibile\n'
                  '• Opporti al trattamento dei dati',
            ),
            _buildSection(
              context,
              '6. Cookie e Tracciamento',
              'Utilizziamo:\n\n'
                  '• Cookie essenziali per il funzionamento dell\'app\n'
                  '• Analytics per migliorare il servizio (anonimizzati)\n'
                  '• Puoi disabilitare alcuni cookie nelle impostazioni',
            ),
            _buildSection(
              context,
              '7. Conservazione dei Dati',
              'Conserviamo i tuoi dati per tutta la durata del tuo account. '
                  'Dopo la cancellazione, i dati vengono eliminati entro 30 giorni, '
                  'eccetto quanto richiesto dalla legge.',
            ),
            _buildSection(
              context,
              '8. Modifiche alla Policy',
              'Potremmo aggiornare questa Privacy Policy periodicamente. '
                  'Ti notificheremo eventuali modifiche sostanziali via email.',
            ),
            _buildSection(
              context,
              '9. Contatti',
              'Per domande sulla privacy:\n\n'
                  '📧 Email: privacy@savy.app\n'
                  '🌐 Web: https://savy.app/privacy\n'
                  '📍 Indirizzo: [Your Address]',
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(BuildContext context, String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
          ),
          const SizedBox(height: 12),
          Text(
            content,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  height: 1.6,
                  color: AppColors.textPrimary,
                ),
          ),
        ],
      ),
    );
  }
}
