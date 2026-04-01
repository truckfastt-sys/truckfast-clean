import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/services/firestore_paths.dart';

/// Loader page that ensures the user edits only their own client record.
/// - If a client document linked to the current uid exists, opens EditClientPage in edit mode.
/// - Otherwise, opens EditClientPage prefilled with the auth name/email to create a new client.
class RegisterClientPage extends StatefulWidget {
  const RegisterClientPage({super.key});

  @override
  State<RegisterClientPage> createState() => _RegisterClientPageState();
}

class _RegisterClientPageState extends State<RegisterClientPage> {

  @override
  Widget build(BuildContext context) {
    final u = auth.FirebaseAuth.instance.currentUser;
    if (u == null) {
      return const Scaffold(body: Center(child: Text('Faça login para continuar.')));
    }

    // Buscar pelo documento do cliente vinculado ao usuário logado. Para compatibilidade com documentos antigos,
    // aceitamos qualquer um dos campos de proprietário: uid, userId ou ownerUid
    final query = FirebaseFirestore.instance
        .collection(FirestorePaths.clients)
        .where(
          Filter.or(
            Filter('uid', isEqualTo: u.uid),
            Filter.or(
              Filter('userId', isEqualTo: u.uid),
              Filter('ownerUid', isEqualTo: u.uid),
            ),
          ),
        )
        .limit(1);

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snap.hasError) {
          debugPrint('[RegisterClientPage] stream error: ${snap.error}');
          return Scaffold(
            appBar: const BackAppBar(title: Text('Meus dados')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Não foi possível carregar seus dados. Tente novamente mais tarde.',
                    style: Theme.of(context).textTheme.bodyMedium),
              ),
            ),
          );
        }

        final docs = snap.data?.docs ?? const [];
        if (docs.isEmpty) {
          // Sem cadastro ainda — mostra chamada para ação para criar
          return Scaffold(
            appBar: const BackAppBar(title: Text('Meus dados')),
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 24),
                  Text('Você ainda não cadastrou seus dados.', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text('Cadastre agora para agilizar compras e orçamentos.', style: Theme.of(context).textTheme.bodyMedium),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () => context.push(AppRoutes.clientOnboarding),
                    icon: Icon(Icons.person_add, color: Theme.of(context).colorScheme.onPrimary),
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      minimumSize: const Size(double.infinity, 52),
                    ),
                    label: const Text('Cadastrar meus dados'),
                  ),
                ],
              ),
            ),
          );
        }

        // Existe cadastro — mostra visão somente leitura com ação para editar
        final d = docs.first;
        final client = Client.fromJson(d.id, d.data());
        return Scaffold(
          appBar: BackAppBar(
            title: const Text('Meus dados'),
            actions: [
              IconButton(
                tooltip: 'Editar',
                onPressed: () => context.push(AppRoutes.editMyClient, extra: client),
                icon: Icon(Icons.edit, color: Theme.of(context).colorScheme.secondary),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _InfoTile(
                icon: client.personType == 'pj' ? Icons.business_outlined : Icons.person_outline,
                label: client.personType == 'pj' ? 'Razão social' : 'Nome',
                value: client.name,
              ),
              _InfoTile(icon: Icons.email_outlined, label: 'E-mail', value: client.email),
              if ((client.phone ?? '').isNotEmpty)
                _InfoTile(icon: Icons.phone_outlined, label: 'Telefone', value: client.phone!),
              if ((client.document ?? '').isNotEmpty)
                _InfoTile(
                  icon: Icons.badge_outlined,
                  // Sempre exibir CNPJ como rótulo no Perfil > Meus dados
                  label: 'CNPJ',
                  value: client.document!,
                ),
              if (client.personType == 'pj')
                _InfoTile(
                  icon: Icons.fact_check_outlined,
                  label: 'Inscrição Estadual',
                  value: client.ieIsenta == true ? 'Isenta' : (client.ie ?? '-'),
                ),
              if ((client.addressData?.toSingleLine() ?? client.address ?? '').isNotEmpty)
                _InfoTile(icon: Icons.location_on_outlined, label: 'Endereço', value: client.addressData?.toSingleLine() ?? client.address!),
              if ((client.notes ?? '').isNotEmpty)
                _InfoTile(icon: Icons.notes_outlined, label: 'Observações', value: client.notes!),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => context.push(AppRoutes.editMyClient, extra: client),
                icon: Icon(Icons.edit, color: Theme.of(context).colorScheme.onPrimary),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  minimumSize: const Size(double.infinity, 48),
                ),
                label: const Text('Editar dados'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(icon, color: cs.primary),
        title: Text(label, style: Theme.of(context).textTheme.labelLarge),
        subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge),
      ),
    );
  }
}
