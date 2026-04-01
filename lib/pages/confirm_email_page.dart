import 'package:flutter/material.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/services/auth_verification_service.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class ConfirmEmailPage extends StatefulWidget {
  const ConfirmEmailPage({super.key});

  @override
  State<ConfirmEmailPage> createState() => _ConfirmEmailPageState();
}

 class _ConfirmEmailPageState extends State<ConfirmEmailPage> {
   bool _sending = false;
   bool _checking = false;
   int _cooldown = 0; // seconds remaining to allow resend
   Timer? _cooldownTimer;

   @override
   void dispose() {
     _cooldownTimer?.cancel();
     super.dispose();
   }

   void _startCooldown([int seconds = 60]) {
     _cooldownTimer?.cancel();
     setState(() => _cooldown = seconds);
     _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
       if (!mounted) return;
       if (_cooldown <= 1) {
         t.cancel();
         setState(() => _cooldown = 0);
       } else {
         setState(() => _cooldown -= 1);
       }
     });
   }

   Future<void> _resend() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _sending = true);
    try {
       debugPrint('Resending verification email to ${user.email}');
       await AuthVerificationService.sendEmailVerification(user);
       debugPrint('Verification email resent successfully.');
      if (!mounted) return;
       ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('E-mail de verificação reenviado. Verifique sua caixa de entrada/spam.')));
       _startCooldown();
    } catch (e) {
       debugPrint('Resend verification error: $e');
       if (!mounted) return;
       final msg = _mapResendError(e);
       ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
       // If throttled, start a longer cooldown to prevent spam
       if (msg.contains('Muitas tentativas')) _startCooldown(120);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _check() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) context.go(AppRoutes.login);
      return;
    }
    setState(() => _checking = true);
    try {
      await user.reload();
      final refreshed = FirebaseAuth.instance.currentUser;
      if (refreshed != null && refreshed.emailVerified) {
        if (mounted) context.go(AppRoutes.home);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ainda não verificado. Verifique seu e-mail e tente novamente.')));
        }
      }
    } catch (e) {
      debugPrint('Check verification error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao verificar status.')));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

   String _mapResendError(Object e) {
     if (e is FirebaseAuthException) {
       switch (e.code) {
         case 'too-many-requests':
           return 'Muitas tentativas neste dispositivo. Aguarde alguns minutos e tente novamente.';
         case 'invalid-recipient-email':
           return 'E-mail inválido. Verifique se o endereço está correto.';
        case 'unauthorized-continue-uri':
          return 'Domínio de retorno não autorizado no Firebase. Tente novamente mais tarde.';
        case 'invalid-continue-uri':
          return 'URL de retorno inválida. Tente novamente mais tarde.';
         default:
           return 'Falha ao reenviar: ${e.message ?? e.code}';
       }
     }
     return 'Não foi possível reenviar. Tente novamente.';
   }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const BackAppBar(title: Text('Confirmar e-mail')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xl),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.lg), gradient: AppGradients.hero),
                  child: Row(children: [
                    CircleAvatar(radius: 28, backgroundColor: colorScheme.onPrimary.withValues(alpha: 0.1), child: Icon(Icons.mark_email_unread, color: colorScheme.onPrimary)),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Confirme seu e-mail ✉️', style: textTheme.titleLarge?.copyWith(color: colorScheme.onPrimary)),
                        const SizedBox(height: 6),
                        Text('Enviamos um link de verificação para:', style: textTheme.bodyMedium?.copyWith(color: colorScheme.onPrimary.withValues(alpha: 0.7))),
                        const SizedBox(height: 4),
                        Text(user?.email ?? '-', style: textTheme.bodyMedium?.copyWith(color: colorScheme.onPrimary)),
                      ]),
                    )
                  ]),
                ),
                const SizedBox(height: AppSpacing.xl),
                Text('Após confirmar o e-mail, clique em "Já confirmei" para entrar.', style: textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.lg),
                 Row(children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _checking ? null : _check,
                      icon: Icon(Icons.verified, color: colorScheme.onPrimary),
                      label: _checking ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Já confirmei'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: OutlinedButton.icon(
                       onPressed: (_sending || _cooldown > 0) ? null : _resend,
                       icon: Icon(Icons.refresh, color: Theme.of(context).colorScheme.primary),
                       label: _sending
                           ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                           : Text(_cooldown > 0 ? 'Reenviar em $_cooldown s' : 'Reenviar e-mail'),
                    ),
                  ),
                ]),
                const SizedBox(height: AppSpacing.md),
                TextButton.icon(
                  onPressed: () async {
                    try {
                      await FirebaseAuth.instance.signOut();
                    } catch (e) {
                      debugPrint('SignOut on confirm page error: $e');
                    }
                    if (mounted) context.go(AppRoutes.login);
                  },
                  icon: Icon(Icons.logout, color: colorScheme.primary),
                  label: const Text('Trocar e-mail'),
                )
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
