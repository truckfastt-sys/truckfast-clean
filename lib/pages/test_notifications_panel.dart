import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:truckfastapp/components/animated_pressable.dart';
import 'package:truckfastapp/services/notifications_service.dart';
import 'package:truckfastapp/config/app_config.dart';
import 'package:truckfastapp/utils/platform_utils.dart';

class TestNotificationsPanel extends StatefulWidget {
  const TestNotificationsPanel({super.key});

  @override
  State<TestNotificationsPanel> createState() => _TestNotificationsPanelState();
}

class _TestNotificationsPanelState extends State<TestNotificationsPanel> {
  bool _busy = false;
  String _status = '';
  NotificationSettings? _settings;
  String _tokenPreview = '';
  String _apnsPreview = '';

  Future<void> _refresh() async {
    if (!AppConfig.enablePushNotifications) {
      setState(() {
        _status = 'Push desabilitado (ENABLE_PUSH=false).';
        _settings = null;
        _tokenPreview = '';
      });
      return;
    }

    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      String apns = '';
      if (!kIsWeb && isIOS) {
        try {
          apns = (await FirebaseMessaging.instance.getAPNSToken())?.trim() ?? '';
        } catch (e) {
          debugPrint('TestNotificationsPanel getAPNSToken failed: $e');
        }
      }
      final token = await FirebaseMessaging.instance.getToken();
      setState(() {
        _settings = settings;
        _tokenPreview = token == null || token.isEmpty ? '' : '${token.substring(0, 14)}… (${token.length} chars)';
        _apnsPreview = apns.isEmpty ? '' : '${apns.substring(0, apns.length.clamp(0, 14))}… (${apns.length} chars)';
      });
    } catch (e) {
      debugPrint('TestNotificationsPanel refresh failed: $e');
      setState(() => _status = 'Falha ao ler status do FCM: $e');
    }
  }

  Future<void> _requestPermission() async {
    setState(() {
      _busy = true;
      _status = '';
    });
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
      setState(() {
        _settings = settings;
        _status = 'Permissão: ${settings.authorizationStatus.name}';
      });
      await _refresh();
    } catch (e) {
      debugPrint('Request notification permission failed: $e');
      setState(() => _status = 'Falhou ao solicitar permissão: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendTest() async {
    setState(() {
      _busy = true;
      _status = '';
    });
    try {
      final result = await NotificationsService.instance.sendTestPush(
        title: 'TruckFast • Teste',
        body: 'Se você tocou aqui, a navegação deve abrir Notificações.',
        route: '/notifications',
      );
      setState(() => _status = result);
    } catch (e) {
      debugPrint('Send test push failed: $e');
      setState(() => _status = 'Falhou: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pushEnabled = AppConfig.enablePushNotifications;
    final authStatus = _settings?.authorizationStatus;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
        children: [
          Text('Push Notifications (FCM)', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            pushEnabled
                ? 'Este painel serve para testar permissão, token e envio de push via Cloud Function.'
                : 'Push está desabilitado por build flag. Ative com --dart-define=ENABLE_PUSH=true',
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          _InfoCard(title: 'Plataforma', value: kIsWeb ? 'Web' : (isIOS ? 'iOS' : isAndroid ? 'Android' : 'Outro')),
          const SizedBox(height: 10),
          _InfoCard(title: 'Permissão', value: authStatus == null ? '—' : authStatus.name),
          const SizedBox(height: 10),
          if (!kIsWeb && isIOS) ...[
            _InfoCard(title: 'APNs token (preview)', value: _apnsPreview.isEmpty ? '—' : _apnsPreview),
            const SizedBox(height: 10),
          ],
          _InfoCard(title: 'Token (preview)', value: _tokenPreview.isEmpty ? '—' : _tokenPreview),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Opacity(
                  opacity: _busy || !pushEnabled ? 0.55 : 1,
                  child: AnimatedPressable(
                    onTap: _busy || !pushEnabled ? () {} : _requestPermission,
                    child: _ActionButton(icon: Icons.notifications_outlined, label: 'Solicitar permissão', color: cs.secondary),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Opacity(
                  opacity: _busy || !pushEnabled ? 0.55 : 1,
                  child: AnimatedPressable(
                    onTap: _busy || !pushEnabled ? () {} : _sendTest,
                    child: _ActionButton(icon: Icons.send_rounded, label: 'Enviar teste', color: cs.primary),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Opacity(
            opacity: _busy ? 0.55 : 1,
            child: AnimatedPressable(
              onTap: _busy ? () {} : _refresh,
              child: _ActionButton(icon: Icons.refresh_rounded, label: 'Atualizar status', color: cs.tertiary),
            ),
          ),
          if (_status.trim().isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Text(_status, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
            ),
          ],
          const SizedBox(height: 16),
          Text('Notas rápidas', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            '• iOS exige APNs (Push Notifications capability + chave APNs no Firebase).\n'
            '• No Android 13+, a permissão POST_NOTIFICATIONS é obrigatória.\n'
            '• O token é salvo no Firestore em users/{uid}/fcm_tokens/{installationId} (e também no doc legado pelo token).',
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.5, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: theme.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        Text(value, style: theme.textTheme.bodyLarge?.copyWith(height: 1.2)),
      ]),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final onColor = color == cs.primary ? cs.onPrimary : (color == cs.secondary ? cs.onSecondary : (color == cs.tertiary ? cs.onTertiary : cs.onPrimary));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: onColor, size: 18),
        const SizedBox(width: 10),
        Flexible(
          child: Text(label, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge?.copyWith(color: onColor)),
        ),
      ]),
    );
  }
}
