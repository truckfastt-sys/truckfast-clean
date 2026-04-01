import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/components/privacy_consent_notice.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _obscure = true;
  bool _resetting = false;
  bool _guestLoading = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      // Ensure web sessions persist across reloads
      if (kIsWeb) {
        try {
          await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
        } catch (e) {
          debugPrint('setPersistence ignored/non-web: $e');
        }
      }
      final email = _emailCtrl.text.trim();
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: _passCtrl.text);
      // Wait for auth state to reflect to avoid potential redirect race
      try {
        await FirebaseAuth.instance.authStateChanges().firstWhere((u) => u != null);
      } catch (_) {}
      final user = cred.user ?? FirebaseAuth.instance.currentUser;
      if (mounted) {
        // Email verification is not required.
        // Keep navigation consistent even if Firebase has emailVerified=false.
        if (user != null) context.go(AppRoutes.home);
      }
    } on FirebaseAuthException catch (e) {
      debugPrint('Login error: ${e.code} ${e.message}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_mapAuthError(e))),
      );
    } catch (e) {
      debugPrint('Login unknown error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Falha ao entrar. Tente novamente.')),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Digite seu e-mail para recuperar a senha.')));
      return;
    }
    setState(() => _resetting = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enviamos um e-mail para redefinir sua senha.')));
    } on FirebaseAuthException catch (e) {
      debugPrint('Password reset error: ${e.code} ${e.message}');
      if (!mounted) return;
      final msg = switch (e.code) {
        'invalid-email' => 'E-mail inválido',
        'user-not-found' => 'Não encontramos usuário com este e-mail',
        _ => 'Não foi possível enviar o e-mail de redefinição.',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      debugPrint('Password reset unknown error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao enviar. Tente novamente.')));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  Future<void> _continueAsGuest() async {
    setState(() => _guestLoading = true);
    try {
      // On web, ensure the anonymous session persists across reloads.
      if (kIsWeb) {
        try {
          await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
        } catch (e) {
          debugPrint('setPersistence ignored/non-web: $e');
        }
      }
      await FirebaseAuth.instance.signInAnonymously();
      try {
        await FirebaseAuth.instance.authStateChanges().firstWhere((u) => u != null);
      } catch (_) {}
      if (!mounted) return;
      context.go(AppRoutes.home);
    } on FirebaseAuthException catch (e) {
      debugPrint('Guest sign-in error: ${e.code} ${e.message}');
      if (!mounted) return;
      final msg = switch (e.code) {
        'operation-not-allowed' => 'Login anônimo não está habilitado no Firebase. Ative "Anonymous" em Authentication → Sign-in method.',
        // Identity Platform / Auth settings may block any user creation (including anonymous).
        // In this case Firebase returns admin-restricted-operation.
        'admin-restricted-operation' => 'Seu projeto Firebase está bloqueando criação de contas (inclui visitante). No Firebase Console, habilite: Authentication → Sign-in method → Anonymous e Authentication → Settings → User actions → "User account creation".',
        _ => 'Não foi possível entrar como visitante. Tente novamente.',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      debugPrint('Guest sign-in unknown error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível entrar como visitante.')));
    } finally {
      if (mounted) setState(() => _guestLoading = false);
    }
  }

  String _mapAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'E-mail inválido';
      case 'user-disabled':
        return 'Usuário desativado';
      case 'user-not-found':
        return 'Usuário não encontrado';
      case 'wrong-password':
        return 'Senha incorreta';
      default:
        return 'Erro ao entrar: ${e.message ?? e.code}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const BackAppBar(title: Text('Entrar')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HeroHeader(title: 'Bem-vindo de volta 👋', subtitle: 'Entre para continuar'),
                  const SizedBox(height: AppSpacing.xl),
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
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
                            onPressed: _isLoading ? null : _signIn,
                            icon: Icon(Icons.login, color: Theme.of(context).colorScheme.onPrimary),
                            label: _isLoading
                                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Text('Entrar'),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: (_isLoading || _resetting) ? null : _resetPassword,
                            icon: Icon(Icons.lock_reset, color: Theme.of(context).colorScheme.primary),
                            label: _resetting
                                ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Text('Esqueci minha senha'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: (_isLoading || _guestLoading) ? null : _continueAsGuest,
                      icon: Icon(Icons.person_outline, color: Theme.of(context).colorScheme.primary),
                      label: _guestLoading
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Continuar como visitante'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Não tem conta?', style: textTheme.bodyMedium),
                      TextButton.icon(
                        onPressed: (_isLoading || _guestLoading) ? null : () => context.push(AppRoutes.signup),
                        icon: Icon(Icons.person_add, color: Theme.of(context).colorScheme.primary),
                        label: const Text('Criar conta'),
                      )
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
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
          CircleAvatar(radius: 28, backgroundColor: colorScheme.onPrimary.withValues(alpha: 0.1), child: Icon(Icons.lock_open, color: colorScheme.onPrimary)),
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
