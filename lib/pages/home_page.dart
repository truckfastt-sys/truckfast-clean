import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/components/gradient_text.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/part_card.dart';
import 'package:truckfastapp/components/auction_card.dart';
import 'package:truckfastapp/components/section_header.dart';
import 'package:truckfastapp/components/skeleton_grid.dart';
import 'package:truckfastapp/components/skeleton_row.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/featured_deal_card.dart';
// Removed WhatsApp/url_launcher usage from Home page as requested
import 'package:truckfastapp/services/notifications_service.dart';
import 'package:flutter/foundation.dart';

class HomePage extends StatelessWidget {
  final bool showBottomNav;
  const HomePage({super.key, this.showBottomNav = true});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (kDebugMode) {
      debugPrint('[HomePage] build: parts=${state.parts.length} auctions=${state.auctions.length} loadingParts=${state.partsLoading} loadingAuctions=${state.auctionsLoading}');
    }
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // Custom App Bar
          SliverAppBar(
            expandedHeight: 120.0,
            floating: true,
            pinned: true,
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsets.only(left: 16, bottom: 16),
              title: GradientText(
                'TruckFastapp',
                gradient: AppGradients.accent,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              background: Container(decoration: const BoxDecoration(gradient: AppGradients.hero)),
            ),
            actions: [
              ValueListenableBuilder<int>(
                valueListenable: NotificationsService.instance.unreadCount,
                builder: (context, unread, _) {
                  final baseIcon = const Icon(Icons.notifications_outlined);
                  final icon = unread > 0 ? Badge.count(count: unread, child: baseIcon) : baseIcon;
                  return IconButton(
                    icon: icon,
                    onPressed: () {
                      NotificationsService.instance.markAllSeen();
                      context.push('/notifications');
                    },
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.only(right: 16.0),
                child: GestureDetector(
                  onTap: () => context.push('/profile'),
                  behavior: HitTestBehavior.opaque,
                  child: Semantics(
                    label: 'Abrir perfil',
                    button: true,
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
                      backgroundImage: (state.currentUser.avatarUrl != null && state.currentUser.avatarUrl!.isNotEmpty)
                          ? NetworkImage(state.currentUser.avatarUrl!)
                          : null,
                      child: (state.currentUser.avatarUrl == null || state.currentUser.avatarUrl!.isEmpty)
                          ? Icon(
                              Icons.person,
                              color: Theme.of(context).colorScheme.onPrimary,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ],
          ),

          // Search Bar
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
              child: TextField(
                textInputAction: TextInputAction.search,
                onSubmitted: (value) {
                  final q = value.trim();
                  if (q.isEmpty) {
                    context.push('/search');
                  } else {
                    context.push('/search?q=${Uri.encodeComponent(q)}');
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Buscar peças, leilões...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => context.push('/search'),
                    child: Container(
                      margin: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.tune, color: Theme.of(context).colorScheme.onPrimary, size: 20),
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surface,
                ),
              ),
            ),
          ),

          // Categories strip
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(left: 16, top: 4, bottom: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Builder(builder: (context) {
                  final colors = [
                    Theme.of(context).colorScheme.primary,
                    Theme.of(context).colorScheme.secondary,
                    Theme.of(context).colorScheme.tertiary,
                  ];
                  final items = <({IconData icon, String label, Color color})>[
                    (icon: Icons.water_drop, label: 'Bombas', color: colors[0]),
                    (icon: Icons.settings_input_composite, label: 'Dosadoras', color: colors[1]),
                    (icon: Icons.memory, label: 'Modulos', color: colors[2]),
                    (icon: Icons.cable, label: 'Chicotes', color: colors[0]),
                    (icon: Icons.precision_manufacturing, label: 'Unidades', color: colors[1]),
                    (icon: Icons.sensors, label: 'Sensores', color: colors[2]),
                     (icon: Icons.space_dashboard, label: 'Paineis', color: colors[0]),
                    (icon: Icons.category, label: 'Outros', color: colors[0]),
                  ];
                  return Row(
                    children: List.generate(items.length, (i) {
                      final it = items[i];
                      return GestureDetector(
                        onTap: () => context.push('/marketplace?category=${Uri.encodeComponent(it.label)}'),
                        child: _CategoryItem(icon: it.icon, label: it.label, color: it.color),
                      );
                    }),
                  );
                }),
              ),
            ),
          ),

          // Daily Deal (Promoção do dia)
          SliverToBoxAdapter(
            child: SectionHeader(title: 'Promoção do dia', onSeeAll: () => context.push('/marketplace')),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Builder(builder: (context) {
                if (state.featuredLoading) {
                  return const SkeletonRow(itemCount: 1, itemWidth: 340, itemHeight: 180);
                }
                final deal = state.featuredPart;
                if (deal == null) {
                  if (state.adminMode) {
                    return EmptyState(
                      icon: Icons.local_fire_department_outlined,
                      title: 'Nenhuma promoção ativa',
                      message: 'Escolha uma peça no marketplace e marque como Promoção do dia.',
                      primaryAction: EmptyStateAction(
                        label: 'Abrir marketplace',
                        onPressed: () => context.push('/marketplace'),
                      ),
                      padding: const EdgeInsets.all(16),
                    );
                  }
                  return EmptyState(
                    icon: Icons.local_fire_department_outlined,
                    title: 'Em breve',
                    message: 'Novas promoções serão exibidas aqui. Confira o marketplace!',
                    primaryAction: EmptyStateAction(label: 'Explorar', onPressed: () => context.push('/marketplace')),
                    padding: const EdgeInsets.all(16),
                  );
                }
                return FeaturedDealCard(part: deal, onTap: () => context.push('/part/${deal.id}'));
              }),
            ),
          ),

          // Auctions Section
          SliverToBoxAdapter(
            child: SectionHeader(
              title: 'Leilões ao Vivo',
              onSeeAll: () => context.push('/auctions'),
            ),
          ),
          SliverToBoxAdapter(
            child: Builder(builder: (context) {
              // Requisito: quando o leilão encerrar, ele deve sair automaticamente
              // tanto da aba Leilões quanto da seção "Leilões ao Vivo" na Home.
              final now = DateTime.now();
              final activeAuctions = state.auctions.where((a) => a.endTime.isAfter(now)).toList(growable: false);

              final loading = state.auctionsLoading && state.auctions.isEmpty;
              if (loading) {
                return const SkeletonRow(itemCount: 3, itemWidth: 280, itemHeight: 320);
              }
              if (activeAuctions.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: EmptyState(
                    icon: Icons.gavel_outlined,
                    title: 'Sem leilões no momento',
                    message: 'Volte mais tarde ou explore o marketplace.',
                    primaryAction: EmptyStateAction(label: 'Ir ao marketplace', onPressed: () => context.push('/marketplace')),
                    padding: const EdgeInsets.all(16),
                  ),
                );
              }
              return SizedBox(
                height: 320,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: activeAuctions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 16),
                  itemBuilder: (context, index) {
                    final auction = activeAuctions[index];
                    return AuctionCard(
                      auction: auction,
                      onTap: () => context.push('/auction/${auction.id}'),
                      isFavorite: state.isFavoriteAuction(auction.id),
                      onToggleFavorite: () => context.read<AppState>().toggleFavoriteAuction(auction.id),
                    );
                  },
                ),
              );
            }),
          ),

          // Marketplace Section
          SliverToBoxAdapter(
            child: SectionHeader(
              title: 'Peças em Destaque',
              onSeeAll: () => context.push('/marketplace'),
            ),
          ),
          if (state.partsLoading && state.parts.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: const SkeletonGrid(itemCount: 6, crossAxisCount: 2, childAspectRatio: 0.7),
            )
          else if (!state.partsLoading && state.parts.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: EmptyState(
                  icon: Icons.shopping_bag_outlined,
                  title: 'Nenhuma peça disponível',
                  message: 'Toque para explorar todas as categorias.',
                  primaryAction: EmptyStateAction(label: 'Explorar marketplace', onPressed: () => context.push('/marketplace')),
                  padding: const EdgeInsets.all(16),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 0.7,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final part = state.parts[index];
                    return PartCard(
                      part: part,
                      onTap: () => context.push('/part/${part.id}'),
                      isFavorite: state.isFavoritePart(part.id),
                      onToggleFavorite: () => context.read<AppState>().toggleFavoritePart(part.id),
                    );
                  },
                  childCount: state.parts.length,
                ),
              ),
            ),
          
          const SliverPadding(padding: EdgeInsets.only(bottom: 80)),
        ],
      ),
      // Removed WhatsApp floating action button per request
      bottomNavigationBar: showBottomNav
          ? NavigationBar(
              selectedIndex: 0,
              onDestinationSelected: (index) {
                switch (index) {
                  case 0:
                    // Already on Home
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
              },
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: 'Início',
                ),
                NavigationDestination(
                  icon: state.cartCount > 0
                      ? Badge.count(count: state.cartCount, child: const Icon(Icons.shopping_bag_outlined))
                      : const Icon(Icons.shopping_bag_outlined),
                  selectedIcon: state.cartCount > 0
                      ? Badge.count(count: state.cartCount, child: const Icon(Icons.shopping_bag))
                      : const Icon(Icons.shopping_bag),
                  label: 'Comprar',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.gavel_outlined),
                  selectedIcon: Icon(Icons.gavel),
                  label: 'Leilão',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: 'Perfil',
                ),
              ],
            )
          : null,
    );
  }
}

class _CategoryItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _CategoryItem({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 16.0),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// WhatsApp FAB removed
