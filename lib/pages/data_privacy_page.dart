import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/config/branding.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:url_launcher/url_launcher.dart';

class DataPrivacyPage extends StatefulWidget {
  const DataPrivacyPage({super.key});

  @override
  State<DataPrivacyPage> createState() => _DataPrivacyPageState();
}

class _DataPrivacyPageState extends State<DataPrivacyPage> {
  bool _deleting = false;

  Future<void> _requestDeletionByEmail() async {
    final uri = Uri(
      scheme: 'mailto',
      path: Branding.supportEmail,
      queryParameters: {
        'subject': 'Solicitação de exclusão de conta e dados',
        'body': 'Olá! Quero solicitar a exclusão da minha conta e dados associados no app.\n\nE-mail da conta: ${FirebaseAuth.instance.currentUser?.email ?? ''}\nUID: ${FirebaseAuth.instance.currentUser?.uid ?? ''}\n\nObrigado(a).',
      },
    );
    try {
      final ok = await launchUrl(uri);
      if (!ok) throw Exception('launchUrl returned false');
    } catch (e) {
      debugPrint('DataPrivacyPage: launch mail failed: $e');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o e-mail.')));
    }
  }

  Future<String?> _askPassword() async {
    final ctrl = TextEditingController();
    try {
      final result = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) {
          final viewInsets = MediaQuery.of(ctx).viewInsets;
          return Padding(
            padding: EdgeInsets.only(left: 16, right: 16, top: 12, bottom: viewInsets.bottom + 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Confirmar senha', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('Por segurança, digite sua senha para confirmar a exclusão.', style: Theme.of(ctx).textTheme.bodyMedium),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Senha',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => ctx.pop(null),
                    child: const Text('Cancelar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => ctx.pop(ctrl.text),
                    child: const Text('Confirmar'),
                  ),
                ),
              ]),
            ]),
          );
        },
      );
      return result?.trim().isEmpty ?? true ? null : result;
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _deleteAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Você não está logado.')));
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir conta?'),
        content: const Text('Isso remove seu acesso e tenta anonimizar seus dados pessoais. Esta ação não pode ser desfeita.'),
        actions: [
          TextButton(onPressed: () => ctx.pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => ctx.pop(true), child: const Text('Excluir')),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _deleting = true);
    try {
      await _anonymizeFirestoreForUser(user.uid);

      try {
        await user.delete();
      } on FirebaseAuthException catch (e) {
        debugPrint('Delete user failed (first attempt): ${e.code} ${e.message}');
        if (e.code == 'requires-recent-login') {
          final password = await _askPassword();
          if (password == null) {
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Exclusão cancelada.')));
            return;
          }
          final email = user.email;
          if (email == null || email.trim().isEmpty) throw Exception('User has no email for reauth');
          final credential = EmailAuthProvider.credential(email: email, password: password);
          await user.reauthenticateWithCredential(credential);
          await user.delete();
        } else {
          rethrow;
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Conta excluída.')));
      context.go(AppRoutes.login);
    } catch (e) {
      debugPrint('DataPrivacyPage: delete account flow failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao excluir. Você pode solicitar por e-mail.')));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _anonymizeFirestoreForUser(String uid) async {
    final db = FirebaseFirestore.instance;
    final now = FieldValue.serverTimestamp();

    // 1) users/{uid}
    try {
      await db.collection(FirestorePaths.users).doc(uid).set({
        'name': 'Usuário removido',
        'email': '',
        'phone': '',
        'deletedAt': now,
        'updatedAt': now,
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Anonymize users/$uid failed: $e');
    }

    // 2) clients where uid == uid (keep record, remove PII)
    try {
      final snap = await db.collection(FirestorePaths.clients).where('uid', isEqualTo: uid).limit(10).get();
      for (final d in snap.docs) {
        await d.reference.set({
          'name': 'Cliente removido',
          'email': '',
          'phone': '',
          'document': '',
          'address': '',
          'notes': '',
          'deletedAt': now,
          'updatedAt': now,
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('Anonymize clients for uid=$uid failed: $e');
    }

    // 3) remove FCM tokens subcollection users/{uid}/fcm_tokens
    try {
      final tokens = await db.collection(FirestorePaths.users).doc(uid).collection(FirestorePaths.userFcmTokens).get();
      for (final t in tokens.docs) {
        await t.reference.delete();
      }
    } catch (e) {
      debugPrint('Delete fcm_tokens for uid=$uid failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: const BackAppBar(title: Text('Dados & Privacidade')),
      body: AbsorbPointer(
        absorbing: _deleting,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Text('Transparência', style: t.titleLarge),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.all(16),
              child: Text(
                '''Este app pode armazenar dados de conta (e-mail) e dados de cadastro de cliente (nome/telefone/documento/endereço), além de informações de compras/pedidos para operar o serviço.

Você pode:
• Ler a Política de Privacidade
• Solicitar ou executar a exclusão da sua conta
''',
                style: t.bodyMedium,
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(children: [
                ListTile(
                  leading: Icon(Icons.privacy_tip_outlined, color: cs.primary),
                  title: const Text('Política de Privacidade'),
                  subtitle: Text(Branding.privacyPolicyUrl),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.privacy),
                ),
                ListTile(
                  leading: Icon(Icons.email_outlined, color: cs.primary),
                  title: const Text('Solicitar exclusão por e-mail'),
                  subtitle: Text(Branding.supportEmail),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: _requestDeletionByEmail,
                ),
              ]),
            ),
            const SizedBox(height: 16),
            Text('Controle da conta', style: t.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: Icon(Icons.delete_forever_outlined, color: cs.error),
                title: const Text('Excluir minha conta'),
                subtitle: const Text('Remove acesso e anonimiza dados pessoais'),
                trailing: _deleting ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right),
                onTap: _deleteAccount,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
