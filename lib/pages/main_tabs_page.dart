import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/pages/home_page.dart';
import 'package:truckfastapp/pages/marketplace_page.dart';
import 'package:truckfastapp/pages/auction_page.dart';
import 'package:truckfastapp/pages/profile_page.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/services/notifications_service.dart';

/// Main tab scaffold with swipeable pages and a bottom NavigationBar.
/// Tabs: Início, Comprar, Leilão, Perfil
class MainTabsPage extends StatefulWidget {
  final int initialIndex;
  final String? marketplaceInitialCategory;
  final String? marketplaceInitialQuery;
  final String? auctionsInitialQuery;

  const MainTabsPage({
    super.key,
    this.initialIndex = 0,
    this.marketplaceInitialCategory,
    this.marketplaceInitialQuery,
    this.auctionsInitialQuery,
  });

  @override
  State<MainTabsPage> createState() => _MainTabsPageState();
}

class _MainTabsPageState extends State<MainTabsPage> {
  late final PageController _controller = PageController(initialPage: widget.initialIndex);
  int _index = 0;
  double _page = 0;
  StreamSubscription<int>? _tabSwitchSub;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _page = widget.initialIndex.toDouble();
    // Register initial tab in global state for back-button behavior on root tabs
    try {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<AppState>().setMainTabIndex(_index);
          // Listen for external tab switch requests
          _tabSwitchSub = context.read<AppState>().tabSwitches.listen((i) {
            if (!mounted) return;
            if (i < 0 || i > 3) return;
            if (i == _index) return;
            setState(() => _index = i);
            _controller.animateToPage(i, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
            _syncUrl(i);
            try { context.read<AppState>().setMainTabIndex(i); } catch (_) {}
          });
        }
      });
    } catch (_) {}
    _controller.addListener(() {
      final p = _controller.page;
      if (p != null && p != _page) {
        setState(() => _page = p);
      }
    });
  }

  void _onItemTapped(int i) {
    if (i == _index) return;
    setState(() => _index = i);
    _controller.animateToPage(i, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    _syncUrl(i);
    // Keep global state aware of tab change (for back behavior)
    try {
      context.read<AppState>().setMainTabIndex(i);
    } catch (_) {}
  }

  void _syncUrl(int i) {
    // Keep the URL in sync with the visible tab
    switch (i) {
      case 0:
        context.go('/');
        break;
      case 1:
        context.go('/marketplace');
        break;
      case 2:
        context.go('/auctions');
        break;
      case 3:
        context.go('/profile');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      body: PageView(
        controller: _controller,
        onPageChanged: (i) {
          setState(() => _index = i);
          _syncUrl(i);
          try {
            context.read<AppState>().setMainTabIndex(i);
          } catch (_) {}
        },
        children: [
          const HomePage(showBottomNav: false),
          MarketplacePage(
            initialCategory: widget.marketplaceInitialCategory,
            initialQuery: widget.marketplaceInitialQuery,
          ),
          AuctionPage(initialQuery: widget.auctionsInitialQuery),
          const ProfilePage(),
        ],
      ),
      bottomNavigationBar: ValueListenableBuilder<int>(
        valueListenable: NotificationsService.instance.unreadCount,
        builder: (context, unread, _) {
          final hasNotifications = unread > 0;
          return SlidingNavigationBar(
            currentPage: _page,
            selectedIndex: _index,
            onTap: _onItemTapped,
            items: [
              const _BarItem(icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Início'),
              _BarItem(
                icon: Icons.shopping_bag_outlined,
                selectedIcon: Icons.shopping_bag,
                label: 'Comprar',
                badgeCount: state.cartCount > 0 ? state.cartCount : null,
              ),
              const _BarItem(icon: Icons.gavel_outlined, selectedIcon: Icons.gavel, label: 'Leilão'),
              _BarItem(icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Perfil', badgeDot: hasNotifications),
            ],
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    try { _tabSwitchSub?.cancel(); } catch (_) {}
    _controller.dispose();
    super.dispose();
  }
}

/// Data object describing a nav item for [SlidingNavigationBar]
class _BarItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int? badgeCount;
  final bool badgeDot;
  const _BarItem({required this.icon, required this.selectedIcon, required this.label, this.badgeCount, this.badgeDot = false});
}

/// A custom bottom navigation bar with a sliding pill indicator that follows
/// the PageView's drag progress. Designed to visually "follow the scroll".
class SlidingNavigationBar extends StatelessWidget {
  final double currentPage; // fractional 0..(n-1)
  final int selectedIndex; // settled index for icon/text emphasis
  final List<_BarItem> items;
  final ValueChanged<int> onTap;

  const SlidingNavigationBar({super.key, required this.currentPage, required this.selectedIndex, required this.items, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final barBg = theme.navigationBarTheme.backgroundColor ?? colorScheme.surface;
    final indicator = theme.navigationBarTheme.indicatorColor ?? colorScheme.primaryContainer;
    final selectedColor = colorScheme.onPrimaryContainer; // good contrast on yellow container
    final unselectedColor = theme.textTheme.bodyMedium?.color ?? colorScheme.onSurface;

    return SafeArea(
      top: false,
      child: Material(
        color: barBg,
        child: DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.dividerTheme.color ?? Colors.black.withValues(alpha: 0.06), width: 0.5))),
          child: SizedBox(
            height: 72,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Defensive guards to avoid rare layout exceptions when this bar is offstage
                final totalWidth = constraints.maxWidth;
                final count = items.length;
                if (totalWidth <= 0 || count <= 0) {
                  // Nothing to layout yet
                  return const SizedBox.shrink();
                }

                final itemWidth = totalWidth / count;
                final pillWidth = (itemWidth - 24).clamp(24.0, itemWidth); // keep a sensible min/max

                // Clamp current page to valid range and fallback to selectedIndex if needed
                double page = currentPage;
                if (page.isNaN || !page.isFinite) page = selectedIndex.toDouble();
                final maxIndex = (count - 1).toDouble();
                if (maxIndex <= 0) page = 0;
                final clamped = page.clamp(0.0, maxIndex);
                final left = clamped * itemWidth + (itemWidth - pillWidth) / 2;

                return Stack(
                  children: [
                    // Sliding pill indicator
                    Positioned(
                      left: left,
                      top: 8,
                      bottom: 8,
                      width: pillWidth,
                      child: IgnorePointer(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 80),
                          curve: Curves.linear,
                          decoration: ShapeDecoration(
                            color: indicator,
                            shape: const StadiumBorder(),
                          ),
                        ),
                      ),
                    ),
                    // Tappable items over the pill
                    Row(
                      children: List.generate(count, (i) {
                        final item = items[i];
                        final isSelected = selectedIndex == i;
                        final iconColor = isSelected ? selectedColor : unselectedColor;
                        final labelStyle = theme.textTheme.labelLarge?.copyWith(color: iconColor, fontWeight: FontWeight.w600);

                        Widget icon = Icon(isSelected ? item.selectedIcon : item.icon, color: iconColor);
                        if (item.badgeDot) {
                          icon = Badge(child: icon);
                        } else if (item.badgeCount != null && item.badgeCount! > 0) {
                          icon = Badge.count(count: item.badgeCount!, child: icon);
                        }

                        return Expanded(
                          child: InkWell(
                            onTap: () => onTap(i),
                            splashFactory: NoSplash.splashFactory,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  icon,
                                  const SizedBox(height: 4),
                                  Text(item.label, style: labelStyle, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
