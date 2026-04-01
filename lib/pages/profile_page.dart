import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/config/branding.dart';
import 'package:url_launcher/url_launcher.dart';
// Removed admin bootstrap helpers and related imports as they are no longer needed

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: const BackAppBar(title: Text('Meu Perfil'), currentMainTabIndex: 3),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const SizedBox(height: 24),
            CircleAvatar(
              radius: 50,
              backgroundImage: (state.currentUser.avatarUrl != null && state.currentUser.avatarUrl!.isNotEmpty)
                  ? NetworkImage(state.currentUser.avatarUrl!)
                  : null,
              child: (state.currentUser.avatarUrl == null || state.currentUser.avatarUrl!.isEmpty)
                  ? const Icon(Icons.person, size: 50)
                  : null,
            ),
            const SizedBox(height: 16),
            Text(
              state.currentUser.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              state.currentUser.email,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 32),

            // A antiga seção "Ativar Admin nas Regras" foi removida após a correção das permissões.

            // Modo Admin: mostrar apenas para administradores e sempre ACIMA do Cadastro de Cliente
            if (state.currentUser.isAdmin) ...[
              SwitchListTile(
                title: const Text('Modo Admin'),
                subtitle: const Text('Habilita edição/exclusão de peças e leilões'),
                value: state.adminMode,
                  onChanged: (v) {
                    context.read<AppState>().setAdminMode(v);
                    if (v && context.mounted) {
                      // Ao ativar modo admin, ir direto para Configurações
                      context.push(AppRoutes.settings);
                    }
                  },
                activeColor: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 8),
            ],

            // Meus dados (disponível para TODOS os usuários)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: Icon(Icons.person_add_outlined, color: Theme.of(context).colorScheme.primary),
                title: const Text('Meus dados', style: TextStyle(fontWeight: FontWeight.w500)),
                subtitle: const Text('Cadastre ou atualize seus dados'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.registerClient),
              ),
            ),
            const SizedBox(height: 8),
            // Atalhos administrativos só aparecem quando o Modo Admin está ligado
            // Itens de administração foram reorganizados dentro de Configurações (abas)
            
            if (state.currentUser.isAdmin && state.adminMode)
              _buildProfileOption(context, Icons.inventory_2_outlined, 'Meus Anúncios', onTap: () => context.push(AppRoutes.myListings)),
            // Acesso via Configurações: Estoque e Compras Finalizadas movidos para abas da página de Configurações
            _buildProfileOption(context, Icons.gavel_outlined, 'Meus Lances', onTap: () => context.push(AppRoutes.myBids)),
            _buildProfileOption(context, Icons.history, 'Histórico de Compras', onTap: () => context.push(AppRoutes.purchaseHistory)),
            _buildProfileOption(context, Icons.favorite_border, 'Favoritos', onTap: () => context.push(AppRoutes.favorites)),
            _buildProfileOption(context, Icons.credit_card, 'Formas de pagamento', onTap: () => context.push(AppRoutes.paymentMethods)),
            if (state.currentUser.isAdmin && state.adminMode)
              _buildProfileOption(context, Icons.settings_outlined, 'Configurações', onTap: () => context.push(AppRoutes.settings)),

            // Fale conosco (WhatsApp)
            _buildProfileOption(
              context,
              Icons.chat_outlined,
              'Fale conosco (WhatsApp)',
              onTap: () => _openWhatsApp(context),
            ),
            _buildProfileOption(
              context,
              Icons.privacy_tip_outlined,
              'Política de Privacidade',
              onTap: () async {
                // Abrir a rota pública interna, que expõe uma URL amigável (/privacy)
                if (context.mounted) context.push(AppRoutes.privacy);
              },
            ),

            _buildProfileOption(
              context,
              Icons.shield_outlined,
              'Dados & Privacidade',
              onTap: () => context.push(AppRoutes.dataPrivacy),
            ),

            _buildProfileOption(
              context,
              Icons.support_agent_outlined,
              'Suporte & Desenvolvedor',
              onTap: () => context.push(AppRoutes.supportDeveloper),
            ),
            
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () async {
                try {
                  await FirebaseAuth.instance.signOut();
                  if (context.mounted) context.go(AppRoutes.login);
                } catch (e) {
                  debugPrint('Sign out failed: $e');
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Falha ao sair. Tente novamente.')),
                    );
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.secondary,
                foregroundColor: Theme.of(context).colorScheme.onSecondary,
                minimumSize: const Size(double.infinity, 50),
              ),
              child: const Text('Sair'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileOption(BuildContext context, IconData icon, String title, {VoidCallback? onTap}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  Future<void> _openWhatsApp(BuildContext context) async {
    final phone = Branding.supportWhatsAppPhone.trim();
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp de suporte não configurado. Use o e-mail em Suporte & Desenvolvedor.')));
      return;
    }
    final sanitized = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (sanitized.length < 10) {
      debugPrint('Branding.supportWhatsAppPhone inválido: "$phone"');
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp de suporte inválido.')));
      return;
    }
    final message = 'Olá! Vim pelo app e preciso de suporte.';
    final url = Uri.parse('https://wa.me/$sanitized?text=${Uri.encodeComponent(message)}');
    try {
      final can = await canLaunchUrl(url);
      if (!can) throw Exception('Não foi possível abrir WhatsApp');
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Falha ao abrir WhatsApp: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')),
        );
      }
    }
  }
}
