import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/auction_card.dart';
import 'package:truckfastapp/components/skeleton_list.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class AuctionPage extends StatefulWidget {
  final String? initialQuery;
  const AuctionPage({super.key, this.initialQuery});

  @override
  State<AuctionPage> createState() => _AuctionPageState();
}

class _AuctionPageState extends State<AuctionPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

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
    final loading = state.auctionsLoading && state.auctions.isEmpty;
    final q = _norm(_query);

    // Requisito: quando o leilão encerrar, ele deve sair automaticamente da aba Leilões.
    final now = DateTime.now();
    final activeAuctions = state.auctions.where((a) => a.endTime.isAfter(now)).toList(growable: false);

    final auctions = q.isEmpty
        ? activeAuctions
        : activeAuctions.where((a) {
            final t = _norm(a.title);
            final d = _norm(a.description);
            final s = _norm(a.sellerName);
            return t.contains(q) || d.contains(q) || s.contains(q);
          }).toList(growable: false);

    return Scaffold(
      appBar: BackAppBar(
        currentMainTabIndex: 2,
        title: const Text('Leilões'),
        actions: [
          if (state.adminMode)
            IconButton(
              tooltip: 'Criar leilão',
              onPressed: () => context.push('/add-part', extra: {'auction': true}),
              icon: const Icon(Icons.add_circle_outline),
            ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          // Search bar
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onSubmitted: (v) => setState(() => _query = v.trim()),
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Buscar em leilões por título, descrição ou vendedor',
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

          // Result count / loading
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Row(children: [
                Icon(Icons.gavel, size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                if (loading)
                  const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  Text('${auctions.length} resultado(s)', style: Theme.of(context).textTheme.labelMedium),
              ]),
            ),
          ),

          if (loading)
            const SkeletonList(itemCount: 4, itemHeight: 320),
          if (!loading && activeAuctions.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: EmptyState(
                  icon: Icons.gavel,
                  title: 'Nenhum leilão disponível',
                  message: 'Volte mais tarde para ver novos itens em disputa.',
                ),
              ),
            ),

          // List of auctions
          if (!loading && activeAuctions.isNotEmpty)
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
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ),
    );
  }
}
