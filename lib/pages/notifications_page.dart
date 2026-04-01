import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint, kIsWeb;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:intl/intl.dart';
import 'package:truckfastapp/utils/time_utils.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:truckfastapp/services/notifications_service.dart';
import 'package:truckfastapp/components/skeleton_list.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/config/app_config.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  Future<NotificationSettings>? _permFuture;
  // Cache thumbnails we resolve so we don't refetch on rebuilds
  final Map<String, String> _thumbCache = {};
  bool _isAdmin = false;

  Future<String> _resolveThumb(String notificationDocId, Map<String, dynamic> data) async {
    // Cache first
    final cached = _thumbCache[notificationDocId];
    if (cached != null) return cached;

    try {
      final directUrl = (data['imageUrl'] as String?)?.trim();
      if (directUrl != null && directUrl.isNotEmpty) {
        _thumbCache[notificationDocId] = directUrl;
        return directUrl;
      }

      final type = (data['type'] as String?) ?? '';
      if (type == 'auction') {
        final auctionId = (data['auctionId'] as String?)?.trim();
        if (auctionId != null && auctionId.isNotEmpty) {
          final doc = await FirebaseFirestore.instance.collection(FirestorePaths.auctions).doc(auctionId).get();
          final url = (doc.data()?['imageUrl'] as String?) ?? '';
          if (url.isNotEmpty) {
            _thumbCache[notificationDocId] = url;
            return url;
          }
        }
      } else if (type == 'marketplace') {
        final partId = (data['partId'] as String?)?.trim();
        if (partId != null && partId.isNotEmpty) {
          final doc = await FirebaseFirestore.instance.collection(FirestorePaths.parts).doc(partId).get();
          final url = (doc.data()?['imageUrl'] as String?) ?? '';
          if (url.isNotEmpty) {
            _thumbCache[notificationDocId] = url;
            return url;
          }
        }
      }
    } catch (e) {
      debugPrint('NotificationsPage: Failed to resolve thumbnail: $e');
    }
    _thumbCache[notificationDocId] = '';
    return '';
  }

  @override
  void initState() {
    super.initState();
    if (AppConfig.enablePushNotifications) {
      _permFuture = FirebaseMessaging.instance.getNotificationSettings();
    }
    // Reset unread badge when opening the notifications page
    // Do it in a post-frame to ensure page transition finishes smoothly
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try { NotificationsService.instance.markAllSeen(); } catch (_) {}
    });
    // Load admin flag for current user to show admin-only notifications
    () async {
      try {
        final uid = auth.FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) {
          final doc = await FirebaseFirestore.instance.collection(FirestorePaths.users).doc(uid).get();
          final data = doc.data();
          final isAdminDoc = (data != null ? (data['isAdmin'] as bool?) : null) ?? false;
          final email = auth.FirebaseAuth.instance.currentUser?.email?.toLowerCase() ?? '';
          if (mounted) setState(() => _isAdmin = isAdminDoc || email == 'truckfastt@gmail.com');
        }
      } catch (e) {
        debugPrint('NotificationsPage: failed to load admin flag: $e');
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final pushEnabled = AppConfig.enablePushNotifications;
    return Scaffold(
      appBar: BackAppBar(
        title: const Text('Notificações'),
        showNotificationsBell: false,
        actions: [
          // Clear all visible notifications
          IconButton(
            tooltip: 'Apagar todas',
            icon: const Icon(Icons.delete_sweep),
            onPressed: () async {
              try {
                final snap = await FirebaseFirestore.instance
                    .collection(FirestorePaths.notifications)
                    .orderBy('createdAt', descending: true)
                    .limit(100)
                    .get();
                if (snap.docs.isEmpty) return;

                final uid = auth.FirebaseAuth.instance.currentUser?.uid;
                // Filter to only the notifications currently visible to the user
                final docs = snap.docs.where((d) {
                  final data = d.data();
                  final audience = (data['audience'] as String?) ?? 'global';
                  if (audience == 'global') return true;
                  if (audience == 'user') {
                    final userId = (data['userId'] as String?) ?? '';
                    return uid != null && uid.isNotEmpty && userId == uid;
                  }
                  if (audience == 'admin') {
                    return _isAdmin;
                  }
                  return false;
                }).toList(growable: false);

                if (docs.isEmpty) return;

                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Apagar todas?'),
                    content: const Text('Isto removerá as notificações visíveis para todos os usuários. Deseja continuar?'),
                    actions: [
                      TextButton(onPressed: () => ctx.pop(false), child: const Text('Cancelar')),
                      FilledButton(onPressed: () => ctx.pop(true), child: const Text('Apagar')),
                    ],
                  ),
                );
                if (confirmed != true) return;

                final batch = FirebaseFirestore.instance.batch();
                for (final d in docs) {
                  batch.delete(d.reference);
                }
                await batch.commit();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Notificações apagadas.')));
              } catch (e) {
                debugPrint('Falha ao apagar todas: $e');
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Falha ao apagar: $e')));
              }
            },
          ),
        ],
      ),
      floatingActionButton: kDebugMode
          ? FloatingActionButton.extended(
              onPressed: () async {
                try {
                  await FirebaseFirestore.instance.collection(FirestorePaths.notifications).add({
                    'type': 'auction',
                    'audience': 'global',
                    'title': 'Novo leilão (teste)',
                    'body': 'Isto é um teste de notificações.',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Notificação de teste criada.')));
                } catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Falha ao criar notificação: $e')));
                }
              },
              icon: const Icon(Icons.send),
              label: const Text('Testar'),
            )
          : null,
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        // Single ordered stream to avoid composite index requirement.
        stream: FirebaseFirestore.instance
            .collection(FirestorePaths.notifications)
            .orderBy('createdAt', descending: true)
            .limit(100)
            .snapshots(),
        builder: (context, snap) {
          final theme = Theme.of(context);
          final uid = auth.FirebaseAuth.instance.currentUser?.uid;
          // Banner: in this release we keep only in-app feed (Firestore). Push can be enabled later.
          final Widget permBanner = pushEnabled
              ? FutureBuilder<NotificationSettings>(
                  future: _permFuture,
                  builder: (context, permSnap) {
                    final settings = permSnap.data;
                    final status = settings?.authorizationStatus;
                    if (status == null || status == AuthorizationStatus.authorized || status == AuthorizationStatus.provisional) {
                      return const SizedBox.shrink();
                    }
                    String message;
                    switch (status) {
                      case AuthorizationStatus.denied:
                        message = kIsWeb
                            ? 'As notificações estão bloqueadas no navegador. Habilite nas configurações do site.'
                            : 'As notificações estão desativadas no iPhone. Habilite em Ajustes > Notificações.';
                        break;
                      case AuthorizationStatus.notDetermined:
                        message = 'Ative as notificações para receber alertas de leilões e pedidos.';
                        break;
                      default:
                        message = 'As notificações podem estar desativadas.';
                    }
                    final bool isBlocked = status == AuthorizationStatus.denied;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Card(
                        color: theme.colorScheme.surface,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Icon(Icons.notifications_off, color: theme.colorScheme.error),
                            const SizedBox(width: 12),
                            Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
                            const SizedBox(width: 12),
                            FilledButton.icon(
                              onPressed: () async {
                                if (isBlocked) {
                                  await showModalBottomSheet(
                                    context: context,
                                    showDragHandle: true,
                                    isScrollControlled: false,
                                    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
                                    builder: (ctx) {
                                      return Padding(
                                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(children: [
                                              Icon(Icons.lock, color: theme.colorScheme.primary),
                                              const SizedBox(width: 8),
                                              Text('Como reativar notificações', style: theme.textTheme.titleMedium),
                                            ]),
                                            const SizedBox(height: 12),
                                            if (kIsWeb) ...[
                                              Text('Você bloqueou as permissões no navegador. Para permitir novamente:', style: theme.textTheme.bodyMedium),
                                              const SizedBox(height: 8),
                                              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                Icon(Icons.looks_one, size: 18, color: theme.colorScheme.primary),
                                                const SizedBox(width: 8),
                                                Expanded(child: Text('Clique no ícone de cadeado ao lado do endereço (barra do navegador).', style: theme.textTheme.bodyMedium)),
                                              ]),
                                              const SizedBox(height: 6),
                                              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                Icon(Icons.looks_two, size: 18, color: theme.colorScheme.primary),
                                                const SizedBox(width: 8),
                                                Expanded(child: Text('Abra "Configurações do site" e em "Notificações" selecione "Permitir".', style: theme.textTheme.bodyMedium)),
                                              ]),
                                              const SizedBox(height: 6),
                                              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                Icon(Icons.looks_3, size: 18, color: theme.colorScheme.primary),
                                                const SizedBox(width: 8),
                                                Expanded(child: Text('Atualize esta página para aplicar as alterações.', style: theme.textTheme.bodyMedium)),
                                              ]),
                                            ] else ...[
                                              Text('No iPhone: Ajustes > Notificações > TruckFastapp > Permitir notificações.', style: theme.textTheme.bodyMedium),
                                            ],
                                            const SizedBox(height: 16),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: FilledButton.icon(
                                                onPressed: () => ctx.pop(),
                                                icon: const Icon(Icons.check),
                                                label: const Text('Entendi'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  );
                                  return;
                                }
                                try {
                                  final s = await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
                                  if (!mounted) return;
                                  setState(() => _permFuture = Future.value(s));
                                } catch (e) {
                                  if (!mounted) return;
                                  final msg = e.toString().contains('permission-blocked')
                                      ? 'As notificações foram bloqueadas no navegador. Habilite nas configurações do site e recarregue a página.'
                                      : 'Não foi possível solicitar permissão.';
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                                }
                              },
                              icon: Icon(isBlocked ? Icons.help_outline : Icons.notifications_active),
                              label: Text(isBlocked ? 'Como ativar' : 'Ativar'),
                            ),
                          ]),
                        ),
                      ),
                    );
                  },
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Card(
                    color: theme.colorScheme.surface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(Icons.notifications_off_outlined, color: theme.colorScheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Push desativado nesta versão', style: theme.textTheme.titleSmall),
                            const SizedBox(height: 4),
                            Text('Você ainda verá as notificações aqui dentro do app. Push (alertas no iPhone) será habilitado em uma próxima atualização.', style: theme.textTheme.bodySmall),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                );

                if (snap.connectionState == ConnectionState.waiting) {
                  return CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: permBanner),
                      const SkeletonList(itemCount: 5, itemHeight: 96),
                    ],
                  );
                }
                // Filter by audience in memory to avoid composite indexes
                final allDocs = snap.data?.docs ?? const [];
                  final docs = allDocs.where((d) {
                  final data = d.data();
                  final audience = (data['audience'] as String?) ?? 'global';
                    if (audience == 'global') return true;
                  if (audience == 'user') {
                    final userId = (data['userId'] as String?) ?? '';
                    return uid != null && uid.isNotEmpty && userId == uid;
                  }
                    if (audience == 'admin') {
                      return _isAdmin;
                    }
                    return false;
                }).toList(growable: false);
                if (docs.isEmpty) {
                  return CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: permBanner),
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: EmptyState(
                            icon: Icons.notifications_none,
                            title: 'Sem notificações por enquanto',
                            message: 'Você verá alertas de leilões, pedidos e mensagens aqui.',
                            primaryAction: EmptyStateAction(
                              label: 'Explorar leilões',
                              onPressed: () => context.push('/auctions'),
                              icon: Icons.gavel,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }

                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(child: permBanner),
                    SliverPadding(
                      padding: const EdgeInsets.all(16),
                      sliver: SliverList.separated(
                        itemBuilder: (context, index) {
                          final doc = docs[index];
                          final data = doc.data();
                          final type = (data['type'] as String?) ?? 'info';
                          final title = (data['title'] as String?) ?? 'Notificação';
                          final body = (data['body'] as String?) ?? '';
                          final ts = data['createdAt'];
                          DateTime? createdAt;
                          if (ts is Timestamp) createdAt = ts.toDate();
                          else if (ts is String) createdAt = DateTime.tryParse(ts);
                          IconData icon;
                          Color color;
                          if (type == 'auction') {
                            icon = Icons.gavel;
                            color = theme.colorScheme.secondary;
                          } else if (type == 'marketplace') {
                            icon = Icons.storefront;
                            color = theme.colorScheme.primary;
                          } else if (type == 'order') {
                            icon = Icons.local_shipping;
                            color = theme.colorScheme.tertiary;
                          } else {
                            icon = Icons.notifications;
                            color = theme.colorScheme.primary;
                          }
                          final timeLabel = createdAt != null ? DateFormat('dd/MM HH:mm', 'pt_BR').format(TimeUtils.toSaoPaulo(createdAt)) : '';
                          final typeLabel = type == 'auction' ? 'Leilão' : type == 'marketplace' ? 'Marketplace' : type == 'order' ? 'Pedido' : 'Info';
                          return Stack(children: [
                            Container(
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () {
                                  final auctionId = data['auctionId'] as String?;
                                  final partId = data['partId'] as String?;
                                  final kind = data['kind'] as String?; // e.g., 'shipping_charge'
                                  final orderId = data['orderId'] as String?;
                                  try {
                                    if (type == 'auction' && (auctionId ?? '').isNotEmpty) {
                                      // Winner notification: deep-link to Pix payment when possible.
                                      if (kind == 'auction_won') {
                                        final orderId = (data['orderId'] as String?)?.trim();
                                        final total = data['total'];
                                        final titlePay = (data['payTitle'] as String?)?.trim();
                                        final imageUrl = (data['imageUrl'] as String?)?.trim();
                                        final q = Uri(queryParameters: {
                                          if ((orderId ?? '').isNotEmpty) 'orderId': orderId!,
                                          'auctionId': auctionId!,
                                          if ((titlePay ?? '').isNotEmpty) 'title': titlePay!,
                                          if (total is num) 'total': total.toDouble().toStringAsFixed(2),
                                          if ((imageUrl ?? '').isNotEmpty) 'imageUrl': imageUrl!,
                                          'quantity': '1',
                                        }).query;
                                        context.push('/pix-pay?$q');
                                      } else {
                                        context.push('/auction/$auctionId');
                                      }
                                    } else if (type == 'marketplace' && (partId ?? '').isNotEmpty) {
                                      context.push('/part/$partId');
                                    } else if (type == 'order') {
                                      // For freight charge notifications, deep-link to purchase history opening the specific order
                                      if ((kind == 'shipping_charge') && (orderId ?? '').isNotEmpty) {
                                        final q = Uri(queryParameters: {'show': orderId}).query; // show=<orderId>
                                        context.push('/purchase-history?$q');
                                      } else {
                                        // Fallback: open purchase history
                                        context.push('/purchase-history');
                                      }
                                    }
                                  } catch (e) {
                                    debugPrint('Notifications: navigation failed: $e');
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    SizedBox(
                                      width: 56,
                                      height: 56,
                                      child: FutureBuilder<String>(
                                        future: _resolveThumb(doc.id, data),
                                        builder: (context, snap) {
                                          final url = snap.data ?? '';
                                          if (url.isNotEmpty) {
                                            return ClipRRect(
                                              borderRadius: BorderRadius.circular(12),
                                              child: AppImage(imageUrl: url, fit: BoxFit.cover),
                                            );
                                          }
                                          return CircleAvatar(backgroundColor: color.withValues(alpha: 0.15), child: Icon(icon, color: color));
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(title, style: theme.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                                        if (body.isNotEmpty)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 4),
                                            child: Text(body, style: theme.textTheme.bodyMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
                                          ),
                                        Padding(
                                          padding: const EdgeInsets.only(top: 8),
                                          child: Row(children: [
                                            _TypeChip(label: typeLabel, icon: icon, color: color),
                                            const SizedBox(width: 12),
                                            if (timeLabel.isNotEmpty)
                                              Icon(Icons.schedule, size: 14, color: theme.colorScheme.onSurfaceVariant),
                                            if (timeLabel.isNotEmpty) const SizedBox(width: 4),
                                            if (timeLabel.isNotEmpty)
                                              Text(timeLabel, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                                          ]),
                                        ),
                                      ]),
                                    ),
                                  ]),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 4,
                              right: 4,
                              child: IconButton(
                                tooltip: 'Apagar',
                                icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                                onPressed: () async {
                                  try {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text('Apagar notificação?'),
                                        content: const Text('Esta ação removerá a notificação para todos os usuários. Deseja continuar?'),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
                                          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Apagar')),
                                        ],
                                      ),
                                    );
                                    if (confirmed != true) return;
                                    await doc.reference.delete();
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Notificação apagada.')));
                                  } catch (e) {
                                    debugPrint('Falha ao apagar notificação: $e');
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Falha ao apagar: $e')));
                                  }
                                },
                              ),
                            ),
                          ]);
                        },
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemCount: docs.length,
                      ),
                    ),
                  ],
                );
              },
          ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;

  const _TypeChip({required this.label, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(label, style: theme.textTheme.labelSmall?.copyWith(color: color)),
      ]),
    );
  }
}
