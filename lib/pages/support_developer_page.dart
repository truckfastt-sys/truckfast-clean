import 'package:flutter/material.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/config/branding.dart';
import 'package:url_launcher/url_launcher.dart';

class SupportDeveloperPage extends StatelessWidget {
  const SupportDeveloperPage({super.key});

  Future<void> _launchMail(BuildContext context) async {
    final email = Branding.supportEmail.trim();
    final uri = Uri(scheme: 'mailto', path: email, queryParameters: {
      'subject': 'Suporte - ${Branding.developerName}',
    });
    try {
      final ok = await launchUrl(uri);
      if (!ok) throw Exception('launchUrl returned false');
    } catch (e) {
      debugPrint('SupportDeveloperPage: mail launch failed: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o e-mail.')));
      }
    }
  }

  Future<void> _launchWebsite(BuildContext context) async {
    final url = Branding.developerWebsite.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Website não configurado.')));
      return;
    }
    try {
      final uri = Uri.parse(url.startsWith('http') ? url : 'https://$url');
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('launchUrl returned false');
    } catch (e) {
      debugPrint('SupportDeveloperPage: website launch failed: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o website.')));
      }
    }
  }

  Future<void> _launchWhatsApp(BuildContext context) async {
    final digits = Branding.supportWhatsAppPhone.trim();
    if (digits.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp não configurado.')));
      return;
    }
    final message = Uri.encodeComponent('Olá! Preciso de suporte no app ${Branding.developerName}.');
    final uri = Uri.parse('https://wa.me/$digits?text=$message');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('launchUrl returned false');
    } catch (e) {
      debugPrint('SupportDeveloperPage: whatsapp launch failed: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    final devName = Branding.developerName;
    final legal = Branding.developerLegalName;
    final email = Branding.supportEmail;
    final phone = Branding.developerPhone;
    final address = Branding.developerAddress;
    final website = Branding.developerWebsite;

    return Scaffold(
      appBar: const BackAppBar(title: Text('Suporte & Desenvolvedor')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text('Informações do desenvolvedor', style: t.titleLarge),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _InfoRow(label: 'Nome', value: devName),
              if (legal.trim().isNotEmpty && legal.trim() != devName.trim()) _InfoRow(label: 'Razão social', value: legal),
              _InfoRow(label: 'E-mail de suporte', value: email),
              if (website.trim().isNotEmpty) _InfoRow(label: 'Website', value: website),
              if (phone.trim().isNotEmpty) _InfoRow(label: 'Telefone', value: phone),
              if (address.trim().isNotEmpty) _InfoRow(label: 'Endereço', value: address),
            ]),
          ),
          const SizedBox(height: 16),
          Text('Suporte', style: t.titleLarge),
          const SizedBox(height: 8),
          Card(
            child: Column(children: [
              ListTile(
                leading: Icon(Icons.mail_outline, color: cs.primary),
                title: const Text('Enviar e-mail para suporte'),
                subtitle: Text(email),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _launchMail(context),
              ),
              if (Branding.supportWhatsAppPhone.trim().isNotEmpty)
                ListTile(
                  leading: Icon(Icons.chat_bubble_outline, color: cs.primary),
                  title: const Text('Falar no WhatsApp'),
                  subtitle: Text(Branding.developerPhone.trim().isNotEmpty ? Branding.developerPhone : Branding.supportWhatsAppPhone),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => _launchWhatsApp(context),
                ),
              if (Branding.developerWebsite.trim().isNotEmpty)
                ListTile(
                  leading: Icon(Icons.language, color: cs.primary),
                  title: const Text('Abrir website'),
                  subtitle: Text(Branding.developerWebsite),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => _launchWebsite(context),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 120, child: Text(label, style: t.labelMedium)),
        const SizedBox(width: 12),
        Expanded(child: Text(value, style: t.bodyMedium)),
      ]),
    );
  }
}
