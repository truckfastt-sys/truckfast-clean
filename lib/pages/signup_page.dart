import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:truckfastapp/models/user.dart' as app_user;
import 'package:truckfastapp/services/email_outbox_service.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/components/privacy_consent_notice.dart';

class SignupPage extends StatefulWidget {
  const SignupPage({super.key});

  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _obscure = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _signup() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      // Ensure web sessions persist across reloads
      if (kIsWeb) {
        try {
          await fb_auth.FirebaseAuth.instance.setPersistence(fb_auth.Persistence.LOCAL);
        } catch (e) {
          debugPrint('setPersistence ignored/non-web: $e');
        }
      }
      final String email = _emailCtrl.text.trim();
      final String password = _passCtrl.text;
      final current = fb_auth.FirebaseAuth.instance.currentUser;
      fb_auth.UserCredential cred;
      // If user is anonymous, link credentials to upgrade the account and preserve data
      if (current != null && current.isAnonymous) {
        final credential = fb_auth.EmailAuthProvider.credential(email: email, password: password);
        cred = await current.linkWithCredential(credential);
      } else {
        cred = await fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(email: email, password: password);
      }
      final uid = cred.user!.uid;
      try { await cred.user!.updateDisplayName(_nameCtrl.text.trim()); } catch (_) {}
      final profile = app_user.User(
        id: uid,
        name: _nameCtrl.text.trim(),
        email: email,
        // Cadastro do app: todos os usuários começam como "Cliente".
        type: app_user.UserType.buyer,
        companyName: null,
        avatarUrl: null,
      );
      await FirebaseFirestore.instance.collection(FirestorePaths.users).doc(uid).set(profile.toJson());

      // Enqueue a welcome email using the Firebase Extension (ext-firestore-send-email-*)
      // This requires the extension to be installed and configured to watch
      // the collection specified by FirestorePaths.mailOutbox (default: `mail`).
      try {
        await EmailOutboxService(FirebaseFirestore.instance).enqueueTextEmail(
          to: email,
          subject: 'Bem-vindo(a)!',
          text: 'Olá ${profile.name},\n\nSua conta foi criada com sucesso.\n\nObrigado!',
        );
      } catch (e) {
        // Non-fatal: account creation should still succeed.
        debugPrint('SignupPage: failed to enqueue welcome email: $e');
      }

      // Ensure auth state has the user, then navigate to confirm page
      try {
        await fb_auth.FirebaseAuth.instance.authStateChanges().firstWhere((u) => u != null);
      } catch (_) {}
      // Email verification is not required.
      if (mounted) context.go(AppRoutes.home);
    } on fb_auth.FirebaseAuthException catch (e) {
      debugPrint('Signup error: ${e.code} ${e.message}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_mapAuthError(e))));
    } catch (e) {
      debugPrint('Signup unknown error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao criar conta. Tente novamente.')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _mapAuthError(fb_auth.FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'E-mail já está em uso';
      case 'invalid-email':
        return 'E-mail inválido';
      case 'weak-password':
        return 'Senha fraca (mínimo 6 caracteres)';
      default:
        return 'Erro ao cadastrar: ${e.message ?? e.code}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const BackAppBar(title: Text('Criar conta')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HeroHeader(title: 'Crie sua conta ✨', subtitle: 'Cadastre-se para começar'),
                  const SizedBox(height: AppSpacing.xl),
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(labelText: 'Nome completo', prefixIcon: Icon(Icons.person)),
                          validator: (v) => (v == null || v.trim().length < 2) ? 'Informe seu nome' : null,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          controller: _emailCtrl,
                          decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.email)),
                          keyboardType: TextInputType.emailAddress,
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o e-mail' : null,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          controller: _passCtrl,
                          decoration: InputDecoration(
                            labelText: 'Senha',
                            prefixIcon: const Icon(Icons.lock),
                            suffixIcon: IconButton(
                              onPressed: () => setState(() => _obscure = !_obscure),
                              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                            ),
                          ),
                          obscureText: _obscure,
                          validator: (v) => (v == null || v.length < 6) ? 'Mínimo 6 caracteres' : null,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: _isLoading ? null : _signup,
                            icon: Icon(Icons.check_circle, color: colorScheme.onPrimary),
                            label: _isLoading
                                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Text('Criar conta'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Já possui conta?', style: textTheme.bodyMedium),
                      TextButton.icon(
                        onPressed: _isLoading ? null : () => context.go(AppRoutes.login),
                        icon: Icon(Icons.login, color: colorScheme.primary),
                        label: const Text('Entrar'),
                      )
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const PrivacyConsentNotice(showButton: true),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xl),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        gradient: AppGradients.hero,
      ),
      child: Row(
        children: [
          CircleAvatar(radius: 28, backgroundColor: colorScheme.onPrimary.withValues(alpha: 0.1), child: Icon(Icons.person_add_alt_1, color: colorScheme.onPrimary)),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: colorScheme.onPrimary)),
              const SizedBox(height: 6),
              Text(subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colorScheme.onPrimary.withValues(alpha: 0.7))),
            ]),
          )
        ],
      ),
    );
  }
}
