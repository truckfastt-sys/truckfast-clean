import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/part_card.dart';
import 'package:truckfastapp/components/auction_card.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final favParts = state.favoriteParts;
    final favAuctions = state.favoriteAuctions;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: BackAppBar(
          title: const Text('Favoritos'),
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.inventory_2_outlined), text: 'Peças'),
            Tab(icon: Icon(Icons.gavel_outlined), text: 'Leilões'),
          ]),
        ),
        body: TabBarView(children: [
          // Peças favoritas
          favParts.isEmpty
              ? const _FavoritesEmpty(icon: Icons.favorite_border, title: 'Sem peças favoritas', message: 'Toque no coração em um anúncio para salvar aqui.')
              : Padding(
                  padding: const EdgeInsets.all(16),
                  child: GridView.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 0.62,
                    ),
                    itemCount: favParts.length,
                    itemBuilder: (context, i) {
                      final p = favParts[i];
                      return PartCard(
                        part: p,
                        onTap: () => context.push('/part/${p.id}'),
                        showQuantityActions: false,
                        isFavorite: state.isFavoritePart(p.id),
                        onToggleFavorite: () => context.read<AppState>().toggleFavoritePart(p.id),
                      );
                    },
                  ),
                ),
          // Leilões favoritos
          favAuctions.isEmpty
              ? const _FavoritesEmpty(icon: Icons.favorite_border, title: 'Sem leilões favoritos', message: 'Toque no coração em um leilão para salvar aqui.')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  itemBuilder: (context, i) {
                    final a = favAuctions[i];
                    return SizedBox(
                      height: 320,
                      child: AuctionCard(
                        auction: a,
                        onTap: () => context.push('/auction/${a.id}'),
                        isFavorite: state.isFavoriteAuction(a.id),
                        onToggleFavorite: () => context.read<AppState>().toggleFavoriteAuction(a.id),
                      ),
                    );
                  },
                  separatorBuilder: (_, __) => const SizedBox(height: 16),
                  itemCount: favAuctions.length,
                ),
        ]),
      ),
    );
  }
}

class _FavoritesEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  const _FavoritesEmpty({required this.icon, required this.title, required this.message});
  @override
  Widget build(BuildContext context) {
    return Center(
      child: EmptyState(icon: icon, title: title, message: message),
    );
  }
}
