import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/components/part_card.dart';
import 'package:truckfastapp/components/skeleton_grid.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/services/part_repository.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class MyListingsPage extends StatelessWidget {
  const MyListingsPage({super.key, this.embedded = false});

  /// When true, renders only the body to allow embedding in tabs.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return StreamBuilder<auth.User?>(
      stream: auth.FirebaseAuth.instance.authStateChanges(),
      builder: (context, userSnap) {
        final user = userSnap.data;
        debugPrint('[MyListingsPage] build: authStream user=${user?.uid ?? 'null'} state=${userSnap.connectionState}');
        final body = (user == null)
            ? () {
                debugPrint('[MyListingsPage] state=not_logged_in');
                return _buildNotLoggedIn(context);
              }()
            : StreamBuilder<List<Part>>(
                stream: PartRepository(FirebaseFirestore.instance).streamPartsByOwner(ownerId: user.uid),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    debugPrint('[MyListingsPage] state=error error=${snapshot.error}');
                    return _buildErrorState(context, snapshot.error);
                  }
                  if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                    debugPrint('[MyListingsPage] state=loading');
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: SkeletonGrid(itemCount: 6, crossAxisCount: 2, childAspectRatio: 0.62),
                    );
                  }
                  final parts = snapshot.data ?? const <Part>[];
                  if (parts.isEmpty) {
                    debugPrint('[MyListingsPage] state=empty');
                    return _buildEmptyState(context);
                  }
                  debugPrint('[MyListingsPage] state=content count=${parts.length}');
                  final theme = Theme.of(context);
                  final cs = theme.colorScheme;
                  return CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Row(
                            children: [
                              Icon(Icons.inventory_2_outlined, size: 20, color: cs.secondary),
                              const SizedBox(width: 8),
                              Text('${parts.length} anúncio${parts.length == 1 ? '' : 's'}', style: theme.textTheme.titleMedium),
                              const Spacer(),
                              // Show quick add button only when not embedded (app bar already provides it)
                            ],
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.all(16),
                        sliver: SliverGrid(
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 16,
                            crossAxisSpacing: 16,
                            childAspectRatio: 0.62,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final part = parts[index];
                              return PartCard(
                                part: part,
                                onTap: () => context.push('/part/${part.id}'),
                                showQuantityActions: true,
                                cartIconKey: null,
                                selectable: false,
                                selected: false,
                                isFavorite: app.isFavoritePart(part.id),
                                onToggleFavorite: () => context.read<AppState>().toggleFavoritePart(part.id),
                              );
                            },
                            childCount: parts.length,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );

        if (embedded) return body;
        return Scaffold(
          appBar: BackAppBar(
            title: const Text('Meus Anúncios'),
            actions: [
              IconButton(
                tooltip: 'Adicionar anúncio',
                onPressed: () => context.push(AppRoutes.addPart),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          body: body,
        );
      },
    );
  }

  Widget _buildNotLoggedIn(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_person_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('Faça login para ver seus anúncios', style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text('Você precisa estar autenticado para listar anúncios publicados por você.', style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => context.go(AppRoutes.login),
              icon: const Icon(Icons.login),
              label: const Text('Fazer login'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inventory_2_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('Você ainda não publicou anúncios', style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text('Toque no botão acima para criar seu primeiro anúncio no marketplace.', style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, Object? error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 12),
            Text('Não foi possível carregar seus anúncios', style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Detalhes: ${error is Exception ? error.toString() : (error?.toString() ?? 'erro desconhecido')}',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
              softWrap: true,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => context.go(AppRoutes.myListings),
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }
}
