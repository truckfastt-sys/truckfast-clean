import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/services/notifications_service.dart';

/// Notifications bell with unread badge, navigates to notifications page.
class NotificationsBell extends StatelessWidget {
  final String tooltip;
  const NotificationsBell({super.key, this.tooltip = 'Notificações'});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotificationsService.instance.unreadCount,
      builder: (context, unread, _) {
        // Dot-only badge style as requested ("bolinha"): shows a small dot when there are unread items
        final baseIcon = const Icon(Icons.notifications_outlined);
        final icon = unread > 0 ? Badge(child: baseIcon) : baseIcon;
        return IconButton(
          tooltip: tooltip,
          icon: icon,
          onPressed: () {
            // Apenas navega; o reset do badge acontece ao abrir a página de notificações
            context.push('/notifications');
          },
        );
      },
    );
  }
}
