import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';

class TermsOfServiceScreen extends ConsumerWidget {
  const TermsOfServiceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Termini di Servizio'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Termini e Condizioni di Savy',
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
              '1. Accettazione dei Termini',
              'Utilizzando Savy, accetti questi Termini di Servizio. '
                  'Se non accetti, ti preghiamo di non utilizzare l\'app.',
            ),
            _buildSection(
              context,
              '2. Descrizione del Servizio',
              'Savy è un\'applicazione di personal finance che utilizza '
                  'intelligenza artificiale per aiutarti a gestire le tue finanze. '
                  'Il servizio include:\n\n'
                  '• Tracciamento spese e entrate\n'
                  '• Analisi finanziaria con AI\n'
                  '• Suggerimenti di ottimizzazione\n'
                  '• Report e statistiche',
            ),
            _buildSection(
              context,
              '3. Account Utente',
              'Per utilizzare Savy devi:\n\n'
                  '• Avere almeno 18 anni\n'
                  '• Fornire informazioni accurate\n'
                  '• Mantenere la sicurezza del tuo account\n'
                  '• Non condividere le tue credenziali\n'
                  '• Notificarci eventuali accessi non autorizzati',
            ),
            _buildSection(
              context,
              '4. Utilizzo Consentito',
              'Ti è consentito:\n\n'
                  '✅ Utilizzare Savy per uso personale\n'
                  '✅ Collegare i tuoi conti bancari (facoltativo)\n'
                  '✅ Esportare i tuoi dati\n\n'
                  'NON ti è consentito:\n\n'
                  '❌ Utilizzare l\'app per attività illegali\n'
                  '❌ Tentare di hackerare o compromettere il servizio\n'
                  '❌ Creare account multipli per eludere limitazioni\n'
                  '❌ Rivendere o distribuire il servizio',
            ),
            _buildSection(
              context,
              '5. Contenuti e Proprietà Intellettuale',
              'Tutto il contenuto di Savy (logo, interfaccia, algoritmi) è '
                  'di proprietà di Savy e protetto da copyright. '
                  'I tuoi dati finanziari rimangono di tua proprietà.',
            ),
            _buildSection(
              context,
              '6. Limitazione di Responsabilità',
              '⚠️ IMPORTANTE:\n\n'
                  'Savy fornisce suggerimenti finanziari basati su AI, ma:\n\n'
                  '• NON siamo consulenti finanziari certificati\n'
                  '• I suggerimenti sono solo informativi\n'
                  '• Non garantiamo risultati specifici\n'
                  '• Non siamo responsabili per decisioni finanziarie prese\n'
                  '• Consulta sempre un professionista per decisioni importanti',
            ),
            _buildSection(
              context,
              '7. Integrazione Bancaria',
              'Se colleghi i tuoi conti bancari:\n\n'
                  '• Utilizziamo provider sicuri e certificati\n'
                  '• NON memorizziamo le tue credenziali bancarie\n'
                  '• Puoi revocare l\'accesso in qualsiasi momento\n'
                  '• Leggi attentamente i termini del provider bancario',
            ),
            _buildSection(
              context,
              '8. Affiliazioni e Pubblicità',
              'Savy può suggerirti offerte di partner affiliati. '
                  'Riceviamo una commissione se ti iscrivi tramite i nostri link. '
                  'Questo non influenza il costo per te.',
            ),
            _buildSection(
              context,
              '9. Modifiche al Servizio',
              'Ci riserviamo il diritto di:\n\n'
                  '• Modificare o interrompere funzionalità\n'
                  '• Cambiare i prezzi (con preavviso di 30 giorni)\n'
                  '• Aggiornare questi Termini (ti notificheremo)',
            ),
            _buildSection(
              context,
              '10. Sospensione e Cancellazione',
              'Possiamo sospendere o cancellare il tuo account se:\n\n'
                  '• Violi questi Termini\n'
                  '• Conduci attività fraudolente\n'
                  '• Su richiesta delle autorità\n\n'
                  'Puoi cancellare il tuo account in qualsiasi momento dalle Impostazioni.',
            ),
            _buildSection(
              context,
              '11. Legge Applicabile',
              'Questi Termini sono regolati dalla legge italiana. '
                  'Eventuali controversie saranno risolte presso il Foro di [Your City], Italia.',
            ),
            _buildSection(
              context,
              '12. Contatti',
              'Per domande sui Termini:\n\n'
                  '📧 Email: legal@savy.app\n'
                  '🌐 Web: https://savy.app/terms\n'
                  '📞 Tel: [Your Phone]',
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
