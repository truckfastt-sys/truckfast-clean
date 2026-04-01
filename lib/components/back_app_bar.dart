import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/nav.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/notifications_bell.dart';

/// A consistent AppBar with a back button that works with go_router.
///
/// Behavior:
/// - If there is a previous route in the stack, it pops.
/// - If on a main tab root (no back stack), it switches to the previous main tab when available;
///   otherwise it goes to Home.
class BackAppBar extends StatelessWidget implements PreferredSizeWidget {
  const BackAppBar({super.key, this.title, this.actions, this.bottom, this.centerTitle, this.showNotificationsBell = true, this.currentMainTabIndex});

  final Widget? title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool? centerTitle;
  final bool showNotificationsBell;
  /// When provided (0: Home, 1: Marketplace, 2: Auctions, 3: Profile),
  /// helps decide tab switching when there is no back stack.
  final int? currentMainTabIndex;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final List<Widget> mergedActions = <Widget>[
      if (showNotificationsBell) const NotificationsBell(),
      ...?actions,
    ];
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: 'Voltar',
        onPressed: () {
          // Debug: trace back navigation behavior
          try {
            debugPrint('[BackAppBar] Arrow tapped. canPop=${context.canPop()}');
          } catch (e) {
            debugPrint('[BackAppBar] Error checking canPop: $e');
          }
          try {
            if (context.canPop()) {
              debugPrint('[BackAppBar] Popping current route');
              context.pop();
            } else {
              // On root tabs without history, prefer switching to the last visited tab
              try {
                int curr = currentMainTabIndex ?? 0;
                int? prev;
                AppState? app;
                try {
                  app = context.read<AppState>();
                  // Prefer explicit current index if provided; otherwise use AppState
                  curr = currentMainTabIndex ?? app.currentMainTabIndex;
                  prev = app.previousMainTabIndex;
                } catch (e) {
                  debugPrint('[BackAppBar] AppState unavailable ($e). Using provided curr=$currentMainTabIndex');
                }
                debugPrint('[BackAppBar] No back stack. currTab=$curr prevTab=$prev');
                // Choose previous tab when available and different; otherwise fallback to Home(0)
                int target;
                if (prev != null && prev != curr) {
                  target = prev;
                } else {
                  target = 0;
                }
                if (app != null) {
                  debugPrint('[BackAppBar] Switching tab via AppState -> $target');
                  app.switchToMainTab(target);
                } else {
                  // Ultimate fallback via router if provider not available
                  switch (target) {
                    case 0:
                      context.go(AppRoutes.home);
                      break;
                    case 1:
                      context.go(AppRoutes.marketplace);
                      break;
                    case 2:
                      context.go(AppRoutes.auctions);
                      break;
                    case 3:
                      context.go(AppRoutes.profile);
                      break;
                  }
                }
              } catch (e) {
                debugPrint('[BackAppBar] Fallback to home due to error: $e');
                context.go(AppRoutes.home);
              }
            }
          } catch (e) {
            debugPrint('[BackAppBar] Navigation error: $e');
          }
        },
      ),
      title: title,
      actions: mergedActions,
      bottom: bottom,
      centerTitle: centerTitle,
    );
  }
}
