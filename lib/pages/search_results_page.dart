import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/part_card.dart';
import 'package:truckfastapp/components/auction_card.dart';
import 'package:truckfastapp/components/skeleton_grid.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class SearchResultsPage extends StatefulWidget {
  final String? initialQuery;
  const SearchResultsPage({super.key, this.initialQuery});

  @override
  State<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends State<SearchResultsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  final Set<String> _prefetchedUrls = <String>{};

  String _norm(String s) => s.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    if (q != null && q.trim().isNotEmpty) {
      _query = q.trim();
      _searchCtrl.text = _query;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final q = _norm(_query);

    final parts = q.isEmpty
        ? state.parts
        : state.parts.where((p) {
            final t = _norm(p.title);
            final d = _norm(p.description);
            final c = _norm(p.category);
            final s = _norm(p.sellerName);
            return t.contains(q) || d.contains(q) || c.contains(q) || s.contains(q);
          }).toList(growable: false);

    final auctions = q.isEmpty
        ? state.auctions
        : state.auctions.where((a) {
            final t = _norm(a.title);
            final d = _norm(a.description);
            final s = _norm(a.sellerName);
            return t.contains(q) || d.contains(q) || s.contains(q);
          }).toList(growable: false);

    final total = parts.length + auctions.length;
    final loadingParts = state.partsLoading && parts.isEmpty;
    final loadingAuctions = state.auctionsLoading && auctions.isEmpty;

    // Prefetch top images for parts and auctions (first row of each)
    if (!loadingParts && parts.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _prefetchList(parts.take(4).map((p) => p.imageUrl)));
    }
    if (!loadingAuctions && auctions.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _prefetchList(auctions.take(3).map((a) => a.imageUrl)));
    }

    return Scaffold(
      appBar: BackAppBar(
        title: const Text('Resultados'),
        actions: [
          IconButton(
            tooltip: 'Filtrar marketplace',
            onPressed: () => context.push('/marketplace?q=${Uri.encodeComponent(_query)}'),
            icon: const Icon(Icons.tune),
          )
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onSubmitted: (v) => setState(() => _query = v.trim()),
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Buscar em peças e leilões',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpar',
                          onPressed: () => setState(() {
                            _query = '';
                            _searchCtrl.clear();
                          }),
                          icon: const Icon(Icons.clear),
                        )
                      : null,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ),

          // Summary row
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: Row(children: [
                const Icon(Icons.search, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    () {
                      if (_query.isEmpty) return '$total resultado(s)';
                      return '$total resultado(s) para "$_query"';
                    }(),
                    style: Theme.of(context).textTheme.labelMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ]),
            ),
          ),

          // Loading placeholder while fetching initial data
          if (loadingParts && loadingAuctions)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              sliver: const SkeletonGrid(itemCount: 6, crossAxisCount: 2, childAspectRatio: 0.7),
            ),

          // Marketplace section
          if (loadingParts && parts.isEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Icon(Icons.shopping_bag, size: 18, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Text('Marketplace', style: Theme.of(context).textTheme.titleSmall),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: const SkeletonGrid(itemCount: 6, crossAxisCount: 2, childAspectRatio: 0.7),
            ),
          ]
          else if (parts.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Icon(Icons.shopping_bag, size: 18, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Text('Marketplace • ${parts.length}', style: Theme.of(context).textTheme.titleSmall),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => context.push('/marketplace?q=${Uri.encodeComponent(_query)}'),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('Abrir'),
                    )
                  ],
                ),
              ),
            ),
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
                    final part = parts[index];
                    return PartCard(
                      part: part,
                      onTap: () => context.push('/part/${part.id}'),
                      isFavorite: state.isFavoritePart(part.id),
                      onToggleFavorite: () => context.read<AppState>().toggleFavoritePart(part.id),
                    );
                  },
                  childCount: parts.length,
                ),
              ),
            ),
          ],

          // Auctions section
          if (auctions.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    Icon(Icons.gavel, size: 18, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Text('Leilões • ${auctions.length}', style: Theme.of(context).textTheme.titleSmall),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => context.push('/auctions?q=${Uri.encodeComponent(_query)}'),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: const Text('Abrir'),
                    )
                  ],
                ),
              ),
            ),
            SliverList.separated(
              itemBuilder: (context, index) {
                final a = auctions[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      height: 320,
                      child: AuctionCard(
                        auction: a,
                        onTap: () => context.push('/auction/${a.id}'),
                        isFavorite: state.isFavoriteAuction(a.id),
                        onToggleFavorite: () => context.read<AppState>().toggleFavoriteAuction(a.id),
                      ),
                    ),
                );
              },
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemCount: auctions.length,
            ),
          ],

          if (total == 0)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.search_off, size: 48, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 12),
                  Text('Nada encontrado', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text('Tente outras palavras-chave ou revise a digitação.', style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
                ]),
              ),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ),
    );
  }

  void _prefetchList(Iterable<String> urls) {
    try {
      for (final url in urls) {
        if (url.isEmpty || _prefetchedUrls.contains(url)) continue;
        _prefetchedUrls.add(url);
        if (url.startsWith('http://') || url.startsWith('https://')) {
          precacheImage(NetworkImage(url), context);
        } else if (!url.startsWith('data:image')) {
          precacheImage(AssetImage(url), context);
        }
      }
    } catch (e) {
      debugPrint('Search prefetch failed: $e');
    }
  }
}
