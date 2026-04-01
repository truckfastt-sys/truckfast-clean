import 'package:flutter/material.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/config/branding.dart';
import 'package:url_launcher/url_launcher.dart';

/// Política de Privacidade (LGPD/GDPR)
/// Rota pública: /privacy
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  Future<void> _openWebVersion(BuildContext context) async {
    final url = Branding.privacyPolicyUrl.trim();
    if (!Branding.hasPublicPrivacyPolicyUrl || url.isEmpty) return;
    try {
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('launchUrl returned false');
    } catch (e) {
      debugPrint('PrivacyPolicyPage: open web policy failed: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir a versão web.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final brand = Branding.marketplaceSellerDisplay;
    const email = Branding.supportEmail;

    return Scaffold(
      appBar: const BackAppBar(title: Text('Política de Privacidade')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.privacy_tip_outlined, size: 28),
              const SizedBox(width: 12),
              Text('Política de Privacidade', style: textTheme.titleLarge),
            ]),
            const SizedBox(height: 8),
            Text('Atualizado em: 16 de março de 2026', style: textTheme.labelMedium),
            if (Branding.hasPublicPrivacyPolicyUrl) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _openWebVersion(context),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Abrir versão web'),
              ),
            ],
            const SizedBox(height: 20),
            _Section(
              title: 'Visão Geral',
              children: [
                Text(
                  'Esta Política de Privacidade descreve como o $brand coleta, usa, compartilha e protege seus dados pessoais quando você utiliza nosso aplicativo e serviços. Cumprimos a Lei Geral de Proteção de Dados (LGPD – Lei nº 13.709/2018) e, quando aplicável, o Regulamento Geral sobre a Proteção de Dados (GDPR).',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            _Section(
              title: 'Dados que Coletamos',
              children: [
                _Bullet('Dados de conta: nome, e-mail e autenticação (Firebase Authentication).'),
                _Bullet('Dados de perfil/cliente: telefone, documento (CPF/CNPJ), endereço e preferências.'),
                _Bullet('Dados de navegação/uso: páginas acessadas, buscas e interações (Analytics, quando habilitado).'),
                _Bullet('Imagens e anexos enviados para criar anúncios (Firebase Storage).'),
                _Bullet('Dados de transação e pedidos, inclusive histórico de compras e lances.'),
              ],
            ),
            _Section(
              title: 'Como Usamos seus Dados',
              children: [
                _Bullet('Prestar e melhorar os serviços do app (compras, anúncios, leilões e suporte).'),
                _Bullet('Autenticar usuários e manter a segurança da conta (Firebase Authentication/App Check).'),
                _Bullet('Armazenar conteúdos enviados, como fotos de anúncios (Firebase Storage).'),
                _Bullet('Processar pedidos e pagamentos (provedores de pagamento).'),
                _Bullet('Cumprir obrigações legais, fiscais e de prevenção a fraudes.'),
              ],
            ),
            _Section(
              title: 'Bases Legais',
              children: [
                _Bullet('Execução de contrato e diligências preliminares.'),
                _Bullet('Cumprimento de obrigação legal/regulatória.'),
                _Bullet('Legítimo interesse, com avaliação de impacto e salvaguardas.'),
                _Bullet('Consentimento, quando exigido (ex.: comunicações de marketing).'),
              ],
            ),
            _Section(
              title: 'Compartilhamento de Dados',
              children: [
                _Bullet('Provedores de infraestrutura: Google Firebase (Auth, Firestore, Storage).'),
                _Bullet('Gateways de pagamento e serviços antifraude, quando necessário.'),
                _Bullet('Autoridades públicas, mediante requisição ou obrigação legal.'),
                _Bullet('Parceiros operacionais estritamente para fins de entrega de serviços.'),
              ],
            ),
            _Section(
              title: 'Armazenamento e Retenção',
              children: [
                _Bullet('Armazenamos dados em datacenters do Google Cloud/Firebase.'),
                _Bullet('Mantemos os dados pelo tempo necessário às finalidades e prazos legais.'),
                _Bullet('Você pode solicitar exclusão; certos dados podem ser retidos por obrigação legal.'),
              ],
            ),
            _Section(
              title: 'Cookies e Tecnologias Semelhantes',
              children: [
                Text(
                  'Podemos utilizar cookies e identificadores no site e no app (Web) para lembrar preferências, manter sessões e medir audiência. Você pode gerenciar cookies pelo seu navegador.',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            _Section(
              title: 'Serviços Firebase que Utilizamos',
              children: [
                _Bullet('Authentication: login por e-mail/senha e conta anônima (quando aplicável).'),
                _Bullet('Cloud Firestore: armazenamento estruturado de dados de anúncios, clientes e pedidos.'),
                 _Bullet('Firebase Storage: upload de imagens.'),
                _Bullet('App Check/Rules: proteção contra abuso e acesso não autorizado.'),
              ],
            ),
            _Section(
              title: 'Seus Direitos (LGPD)',
              children: [
                _Bullet('Confirmação da existência de tratamento e acesso aos dados.'),
                _Bullet('Correção de dados incompletos, inexatos ou desatualizados.'),
                _Bullet('Anonimização, bloqueio ou eliminação de dados desnecessários ou excessivos.'),
                _Bullet('Portabilidade, mediante solicitação expressa e observados segredos comercial e industrial.'),
                _Bullet('Eliminação de dados tratados com consentimento.'),
                _Bullet('Informação sobre compartilhamento e sobre a possibilidade de não fornecer consentimento.'),
                _Bullet('Revogação do consentimento, quando aplicável.'),
              ],
            ),
            _Section(
              title: 'Transferências Internacionais',
              children: [
                Text(
                  'Dados podem ser processados em outros países onde o Firebase/Google mantém infraestrutura. Adotamos salvaguardas adequadas conforme a LGPD e, quando aplicável, o GDPR.',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            _Section(
              title: 'Segurança',
              children: [
                Text(
                  'Empregamos medidas técnicas e administrativas para proteger os dados pessoais. Nenhuma plataforma é 100% segura; em caso de incidentes relevantes, notificaremos os titulares e autoridades conforme exigido.',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            _Section(
              title: 'Crianças e Adolescentes',
              children: [
                Text(
                  'Nossos serviços não são direcionados a menores de 18 anos. Caso identifiquemos dados coletados indevidamente, tomaremos medidas para exclusão.',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            _Section(
              title: 'Alterações desta Política',
              children: [
                Text(
                  Branding.hasPublicPrivacyPolicyUrl
                      ? 'Podemos atualizar esta Política periodicamente. A versão vigente estará sempre disponível em ${Branding.privacyPolicyUrl} e nesta tela do aplicativo.'
                      : 'Podemos atualizar esta Política periodicamente. A versão vigente estará sempre disponível nesta tela do aplicativo. Para publicar também fora do app, configure um URL público com --dart-define=PRIVACY_POLICY_URL=https://.../privacy.',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            _Section(
              title: 'Contato do Encarregado (DPO)',
              children: [
                Text(
                  'Para exercer seus direitos ou tirar dúvidas sobre privacidade e proteção de dados, entre em contato:',
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  '$brand – Encarregado/DPO\nE-mail: $email',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            const SizedBox(height: 24),
          ]),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: textTheme.titleMedium),
        const SizedBox(height: 8),
        ...children,
      ]),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Icon(Icons.circle, size: 6),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: textTheme.bodyMedium, softWrap: true)),
      ]),
    );
  }
}
