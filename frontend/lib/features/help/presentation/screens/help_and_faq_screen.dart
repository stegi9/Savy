import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/services/haptic_service.dart';

class HelpAndFAQScreen extends ConsumerWidget {
  const HelpAndFAQScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aiuto & FAQ'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Text(
              'Come possiamo aiutarti?',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Trova risposte alle domande più frequenti',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 32),

            // Quick Actions
            _buildQuickAction(
              context,
              icon: Icons.email_outlined,
              title: 'Contatta Supporto',
              subtitle: 'support@savy.app',
              onTap: () => _launchEmail(),
            ),
            const SizedBox(height: 12),
            _buildQuickAction(
              context,
              icon: Icons.language,
              title: 'Visita il Sito',
              subtitle: 'www.savy.app',
              onTap: () => _launchURL('https://savy.app'),
            ),
            const SizedBox(height: 12),
            _buildQuickAction(
              context,
              icon: Icons.video_library_outlined,
              title: 'Video Tutorial',
              subtitle: 'Guarda le guide video',
              onTap: () => _launchURL('https://savy.app/tutorials'),
            ),

            const SizedBox(height: 40),

            // FAQ Section
            Text(
              'Domande Frequenti',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 20),

            _buildFAQItem(
              context,
              question: 'Come funziona Savy?',
              answer:
                  'Savy è un\'app di personal finance che utilizza l\'intelligenza artificiale (Google Gemini) per aiutarti a gestire le tue finanze. Puoi tracciare spese, ricevere consigli personalizzati dall\'AI coach, ottimizzare le bollette e visualizzare report dettagliati.',
            ),

            _buildFAQItem(
              context,
              question: 'I miei dati sono sicuri?',
              answer:
                  'Assolutamente sì! Utilizziamo:\n• Crittografia TLS/HTTPS per tutti i dati in transito\n• Password hashate con Argon2\n• Autenticazione biometrica opzionale\n• Storage sicuro per dati sensibili\n• Conformità GDPR per i dati europei',
            ),

            _buildFAQItem(
              context,
              question: 'Come collego il mio conto bancario?',
              answer:
                  'Vai su Settings → Collega Banca. Utilizziamo provider sicuri certificati (Open Banking) per importare automaticamente le tue transazioni. NON memorizziamo mai le tue credenziali bancarie.',
            ),

            _buildFAQItem(
              context,
              question: 'Cosa fa l\'AI Coach?',
              answer:
                  'L\'AI Coach analizza le tue abitudini finanziarie e ti fornisce:\n• Consigli personalizzati per risparmiare\n• Analisi spese per categoria\n• Alert su budget superato\n• Suggerimenti per ottimizzare bollette\n• Risposte a domande finanziarie',
            ),

            _buildFAQItem(
              context,
              question: 'Come funzionano le affiliazioni?',
              answer:
                  'Savy ti suggerisce offerte migliori per energia, telefonia, abbonamenti. Se ti iscrivi tramite i nostri link affiliati, riceviamo una piccola commissione. Questo non influenza il prezzo per te e ci aiuta a mantenere l\'app gratuita.',
            ),

            _buildFAQItem(
              context,
              question: 'Posso usare Savy offline?',
              answer:
                  'Sì! Savy salva i tuoi dati localmente sul dispositivo. Puoi visualizzare transazioni, categorie e report anche senza connessione. I dati si sincronizzeranno automaticamente quando tornerai online.',
            ),

            _buildFAQItem(
              context,
              question: 'Come posso esportare i miei dati?',
              answer:
                  'Vai su Settings → Privacy & Dati → Esporta i Tuoi Dati. Riceverai un file JSON con tutte le tue informazioni (GDPR compliant). Puoi anche eliminare il tuo account permanentemente da questa sezione.',
            ),

            _buildFAQItem(
              context,
              question: 'Savy è gratuito?',
              answer:
                  'Savy offre un piano base gratuito con tutte le funzionalità principali. In futuro potrebbero esserci funzionalità premium opzionali.',
            ),

            _buildFAQItem(
              context,
              question: 'Come disattivo le notifiche push?',
              answer:
                  'Vai su Settings → Notifiche e disattiva le categorie che non ti interessano. Puoi anche disabilitare completamente le notifiche dalle impostazioni del sistema operativo.',
            ),

            _buildFAQItem(
              context,
              question: 'Posso usare Savy su più dispositivi?',
              answer:
                  'Sì! Accedi con lo stesso account su tutti i tuoi dispositivi. I dati si sincronizzeranno automaticamente tramite cloud.',
            ),

            _buildFAQItem(
              context,
              question: 'Come cambio la mia password?',
              answer:
                  'Vai su Settings → Account → Cambia Password. Oppure usa "Password dimenticata?" nella schermata di login per reimpostarla via email.',
            ),

            _buildFAQItem(
              context,
              question: 'Supportate il dark mode?',
              answer:
                  'Sì! Vai su Settings → Aspetto → Dark Mode. L\'app supporta anche il tema automatico che segue le impostazioni di sistema.',
            ),

            const SizedBox(height: 40),

            // Still have questions?
            Center(
              child: Column(
                children: [
                  Text(
                    'Hai ancora domande?',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () {
                      HapticService.mediumImpact();
                      _launchEmail();
                    },
                    icon: const Icon(Icons.email_outlined),
                    label: const Text('Contatta il Supporto'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickAction(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: () {
        HapticService.lightImpact();
        onTap();
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppColors.divider,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppColors.primary, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _buildFAQItem(
    BuildContext context, {
    required String question,
    required String answer,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        collapsedShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        backgroundColor: Theme.of(context).cardColor,
        collapsedBackgroundColor: Theme.of(context).cardColor,
        title: Text(
          question,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        children: [
          Text(
            answer,
            style: const TextStyle(
              fontSize: 15,
              height: 1.6,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        onExpansionChanged: (expanded) {
          if (expanded) {
            HapticService.lightImpact();
          }
        },
      ),
    );
  }

  Future<void> _launchEmail() async {
    final Uri emailUri = Uri(
      scheme: 'mailto',
      path: 'support@savy.app',
      query: 'subject=Savy App Support Request',
    );
    if (await canLaunchUrl(emailUri)) {
      await launchUrl(emailUri);
    }
  }

  Future<void> _launchURL(String url) async {
    final Uri uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
