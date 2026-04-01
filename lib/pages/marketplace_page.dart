import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
// Use package imports per style guide
import 'package:truckfastapp/config/app_config.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/part_card.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/models/auction.dart';
import 'package:truckfastapp/components/skeleton_grid.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/utils/time_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MarketplacePage extends StatefulWidget {
  final String? initialCategory;
  final String? initialQuery;
  const MarketplacePage({super.key, this.initialCategory, this.initialQuery});

  @override
  State<MarketplacePage> createState() => _MarketplacePageState();
}

class _MarketplacePageState extends State<MarketplacePage> {
  bool _isLoading = false;
  final GlobalKey _cartIconKey = GlobalKey();
  // Cache urls already prefetched to avoid redundant work
  final Set<String> _prefetchedUrls = <String>{};
  // Multi-select category filters; empty set = all
  final Set<String> _selectedCategories = <String>{};
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
    // Admin: selection for auction
    bool _selectingForAuction = false;
    final Set<String> _selectedPartIds = <String>{};

  // Central place for marketplace filters (labels must match Part.category)
  static const List<String> _categoryLabels = <String>[
    'Bombas', 'Dosadoras', 'Modulos', 'Chicotes', 'Unidades', 'Sensores', 'Paineis',
  ];
  static const String _othersLabel = 'Outros';

  String _norm(String s) => s.trim().toLowerCase();
  Set<String> get _selectedNorm => _selectedCategories.map(_norm).toSet();
  Set<String> get _labelsNorm => _categoryLabels.map(_norm).toSet();

  @override
  void initState() {
    super.initState();
    final cat = widget.initialCategory;
    if (cat != null && cat.isNotEmpty) {
      // Preselect incoming category. Accept any label; "Outros" handled in filter logic below.
      _selectedCategories.add(cat);
    }
    final q = widget.initialQuery;
    if (q != null && q.trim().isNotEmpty) {
      _query = q.trim();
      _searchCtrl.text = _query;
    }
  }

  Future<void> _handleSeed() async {
    if (_isLoading) return;
    final appState = context.read<AppState>();
    final before = appState.parts.length;
    setState(() => _isLoading = true);
    try {
      await appState.seedMarketplaceExamples();
      // Aguarda um frame para o provider notificar e a UI reconstruir
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final after = appState.parts.length;
      if (after > before) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Exemplos carregados com sucesso.')));
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nada para carregar: já existem itens.')));
        }
      }
    } catch (e) {
      debugPrint('Marketplace seed button error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao carregar exemplos.')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Select only the fields that should trigger rebuilds for this page.
    final allParts = context.select<AppState, List<Part>>((s) => s.parts);
    final partsLoading = context.select<AppState, bool>((s) => s.partsLoading);
    final cartCount = context.select<AppState, int>((s) => s.cartCount);
    final adminMode = context.select<AppState, bool>((s) => s.adminMode);
    final loading = partsLoading && allParts.isEmpty;
    // Compute filtered list based on selected categories + text query
    final bool hasCategoryFilters = _selectedCategories.isNotEmpty;
    final sel = _selectedNorm;
    final labelsNorm = _labelsNorm;
    final base = hasCategoryFilters
        ? allParts.where((p) {
            final pc = _norm(p.category);
            final inKnownCategory = labelsNorm.contains(pc);
            final isSelected = sel.contains(pc);
            final includeAsOther = sel.contains(_norm(_othersLabel)) && !inKnownCategory;
            return isSelected || includeAsOther;
          }).toList(growable: false)
        : allParts;

    final q = _norm(_query);
    final parts = q.isEmpty
        ? base
        : base.where((p) {
            final t = _norm(p.title);
            final d = _norm(p.description);
            final c = _norm(p.category);
            return t.contains(q) || d.contains(q) || c.contains(q);
          }).toList(growable: false);

    // Prefetch the first few visible images to avoid jank on first paint/hero
    if (!loading && parts.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _prefetchTopImages(parts));
    }
    return Scaffold(
      appBar: BackAppBar(
        currentMainTabIndex: 1,
        title: const Text('Marketplace'),
        actions: [
          if (adminMode)
            IconButton(
              tooltip: 'Adicionar anúncio',
              onPressed: () => context.push('/add-part'),
              icon: const Icon(Icons.add_circle_outline),
            ),
          if (adminMode)
            IconButton(
              tooltip: _selectingForAuction ? 'Cancelar seleção' : 'Selecionar para leilão',
              onPressed: () {
                setState(() {
                  if (_selectingForAuction) {
                    _selectingForAuction = false;
                    _selectedPartIds.clear();
                  } else {
                    _selectingForAuction = true;
                  }
                });
              },
              icon: Icon(_selectingForAuction ? Icons.close : Icons.checklist_outlined),
            ),
          // Cart badge
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  key: _cartIconKey,
                  child: IconButton(
                    tooltip: 'Carrinho',
                    onPressed: () => context.push('/cart'),
                    icon: const Icon(Icons.shopping_cart_outlined),
                  ),
                ),
                if (cartCount > 0)
                  Positioned(
                    right: 4,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('$cartCount', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onPrimary)),
                    ),
                  ),
              ],
            ),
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
                  hintText: 'Buscar por título, descrição ou categoria',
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
          // Loading state before first data arrives
          if (loading)
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: const SkeletonGrid(itemCount: 6, crossAxisCount: 2, childAspectRatio: 0.62),
            ),
          // Empty state when absolutely no parts are available (and not loading)
          if (!loading && allParts.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shopping_bag_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 12),
                    Text('Nenhum item disponível ainda', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      AppConfig.disableManualSeed
                          ? 'Adicione novos itens ou volte mais tarde.'
                          : 'Toque abaixo para carregar alguns exemplos.',
                      style: Theme.of(context).textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    if (!AppConfig.disableManualSeed) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _isLoading ? null : _handleSeed,
                        icon: _isLoading
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.downloading_outlined),
                        label: Text(_isLoading ? 'Carregando…' : 'Carregar exemplos'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          // Filters row
          if (!loading && allParts.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          // "Todos" chip to clear filters quickly
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: const Text('Todos'),
                              selected: _selectedCategories.isEmpty,
                              onSelected: (_) => setState(() => _selectedCategories.clear()),
                              showCheckmark: false,
                            ),
                          ),
                          for (final label in _categoryLabels)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: FilterChip(
                                label: Text(label),
                                selected: _selectedCategories.contains(label),
                                onSelected: (v) => setState(() {
                                  if (v) {
                                    _selectedCategories.add(label);
                                  } else {
                                    _selectedCategories.remove(label);
                                  }
                                }),
                                showCheckmark: false,
                              ),
                            ),
                          // Include "Outros" to catch legacy/uncategorized items
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: const Text('Outros'),
                              selected: _selectedCategories.contains(_othersLabel),
                              onSelected: (v) => setState(() {
                                if (v) {
                                  _selectedCategories.add(_othersLabel);
                                } else {
                                  _selectedCategories.remove(_othersLabel);
                                }
                              }),
                              showCheckmark: false,
                            ),
                          ),
                          if (_selectedCategories.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => setState(() => _selectedCategories.clear()),
                              icon: const Icon(Icons.clear_all, size: 18),
                              label: const Text('Limpar'),
                            ),
                        ],
                      ),
                    ),
                    // Results count
                    Padding(
                      padding: const EdgeInsets.only(top: 8, left: 4),
                      child: Text(
                        () {
                          final hasFilters = hasCategoryFilters || _query.isNotEmpty;
                          if (!hasFilters) return '${parts.length} resultado(s)';
                          final partsOf = <String>[];
                          if (hasCategoryFilters) partsOf.add(_selectedCategories.join(', '));
                          if (_query.isNotEmpty) partsOf.add('"$_query"');
                          return '${parts.length} resultado(s) em ${partsOf.join(' + ')}';
                        }(),
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (!loading && parts.isNotEmpty)
            SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                  // Increase vertical space to accommodate quantity selector and button
                  childAspectRatio: 0.62,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final part = parts[index];
                  // Provider forbids `context.select` directly inside a Sliver* itemBuilder.
                  // Wrap the content in a Builder so each cell can listen independently.
                  return Builder(
                    builder: (context) {
                      final isFav = context.select<AppState, bool>((s) => s.isFavoritePart(part.id));
                      return PartCard(
                        part: part,
                        onTap: () => context.push('/part/${part.id}'),
                        showQuantityActions: true,
                        cartIconKey: _cartIconKey,
                        selectable: _selectingForAuction,
                        selected: _selectedPartIds.contains(part.id),
                        onSelectedChanged: (v) {
                          setState(() {
                            if (v) {
                              _selectedPartIds.add(part.id);
                            } else {
                              _selectedPartIds.remove(part.id);
                            }
                          });
                        },
                        isFavorite: isFav,
                        onToggleFavorite: () => context.read<AppState>().toggleFavoritePart(part.id),
                      );
                    },
                  );
                },
                childCount: parts.length,
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _selectingForAuction
          ? SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.25))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selectedPartIds.isEmpty
                            ? 'Selecione peças para enviar ao leilão'
                            : '${_selectedPartIds.length} selecionada(s)',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _selectedPartIds.isEmpty ? null : () => _openAuctionSheet(context),
                      icon: const Icon(Icons.gavel, color: Colors.white),
                      label: const Text('Enviar para leilão'),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  void _prefetchTopImages(List<Part> parts) {
    try {
      // Prefetch up to 6 top items (2x3 grid rows) to balance performance
      final top = parts.take(6);
      for (final p in top) {
        final url = p.imageUrl;
        if (url.isEmpty || _prefetchedUrls.contains(url)) continue;
        _prefetchedUrls.add(url);
        if (url.startsWith('http://') || url.startsWith('https://')) {
          precacheImage(NetworkImage(url), context);
        } else if (!url.startsWith('data:image')) {
          precacheImage(AssetImage(url), context);
        }
      }
    } catch (e) {
      debugPrint('Marketplace prefetch failed: $e');
    }
  }

  Future<void> _openAuctionSheet(BuildContext context) async {
    final state = context.read<AppState>();
    if (!state.adminMode) return;
    // Encerramento padronizado em America/Sao_Paulo (UTC-3) às 21:00
    final DateTime computedEndAt = TimeUtils.standardAuctionEndUtcFromNow();

    // Local-only test unlock (same key used in AddPartPage)
    bool manualUnlocked = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      manualUnlocked = prefs.getBool('manualAuctionEndUnlocked') ?? false;
      debugPrint('MarketplacePage: manualAuctionEndUnlocked(local)=$manualUnlocked');
    } catch (e) {
      debugPrint('MarketplacePage: failed to load manualAuctionEndUnlocked: $e');
    }

    DateTime? manualEndTime;
    bool overrideEndTime = false;

    Future<void> toggleUnlock(BuildContext dialogContext) async {
      final next = !manualUnlocked;
      final ok = await showDialog<bool>(
        context: dialogContext,
        builder: (dCtx) => AlertDialog(
          title: Text(next ? 'Liberar modo teste?' : 'Desativar modo teste?'),
          content: Text(
            next
                ? 'Isso libera o encerramento manual do leilão neste aparelho (para testes).'
                : 'Isso desativa o encerramento manual neste aparelho.',
          ),
          actions: [
            TextButton(onPressed: () => dCtx.pop(false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => dCtx.pop(true), child: const Text('Confirmar')),
          ],
        ),
      );
      if (ok != true) return;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('manualAuctionEndUnlocked', next);
        manualUnlocked = next;
        ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(
          content: Text(next ? 'Encerramento manual (teste) liberado neste aparelho.' : 'Encerramento manual (teste) desativado.'),
        ));
        debugPrint('MarketplacePage: manualAuctionEndUnlocked(local) set to $next');
      } catch (e) {
        debugPrint('MarketplacePage: failed to toggle manualAuctionEndUnlocked: $e');
        ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('Não foi possível liberar o modo teste.')));
      }
    }

    Future<DateTime?> pickManualEnd(BuildContext pickerContext) async {
      final now = DateTime.now();
      final current = (manualEndTime ?? now.add(const Duration(minutes: 30)));
      final date = await showDatePicker(
        context: pickerContext,
        firstDate: now.subtract(const Duration(days: 1)),
        lastDate: now.add(const Duration(days: 365)),
        initialDate: current,
      );
      if (date == null) return null;
      final time = await showTimePicker(context: pickerContext, initialTime: TimeOfDay.fromDateTime(current));
      if (time == null) return null;
      return DateTime(date.year, date.month, date.day, time.hour, time.minute);
    }

    // Lance inicial fixo em 100
    final minBidCtrl = TextEditingController(text: '100');
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: StatefulBuilder(
            builder: (ctx, setM) {
              String fmt(DateTime dt) => TimeUtils.formatSaoPauloDateTime(dt);
              final chosenEnd = (overrideEndTime && manualUnlocked && manualEndTime != null) ? manualEndTime! : computedEndAt;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(
                      children: [
                        Icon(Icons.gavel, color: Theme.of(ctx).colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('Criar leilão para ${_selectedPartIds.length} peça(s)', style: Theme.of(ctx).textTheme.titleMedium),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Encerramento do leilão', style: Theme.of(ctx).textTheme.labelMedium),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: manualUnlocked ? 'Encerramento' : 'Encerramento (padronizado)',
                        prefixIcon: const Icon(Icons.schedule),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        helperText: manualUnlocked
                            ? 'Padrão: 21:00. Você pode usar encerramento manual para testes.'
                            : 'Encerramento sempre às 21:00 (America/Sao_Paulo). Toque no cadeado para liberar testes.',
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(children: [
                          Expanded(child: Text('Encerra em ${fmt(chosenEnd)}', style: Theme.of(ctx).textTheme.bodyMedium)),
                          IconButton(
                            tooltip: manualUnlocked ? 'Modo teste liberado' : 'Liberar modo teste',
                            onPressed: () async {
                              debugPrint('MarketplacePage: lock tapped');
                              await toggleUnlock(ctx);
                              setM(() {});
                            },
                            icon: Icon(
                              manualUnlocked ? Icons.lock_open_outlined : Icons.lock_outline,
                              color: manualUnlocked ? Theme.of(ctx).colorScheme.primary : Theme.of(ctx).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),
                  Opacity(
                    opacity: manualUnlocked ? 1 : 0.55,
                    child: SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                      title: const Text('Encerramento manual (teste)'),
                      subtitle: Text(
                        manualUnlocked
                            ? 'Defina uma data/hora diferente do padrão das 21:00'
                            : 'Bloqueado. Toque no cadeado acima para liberar neste aparelho.',
                      ),
                      value: overrideEndTime,
                      onChanged: !manualUnlocked
                          ? null
                          : (v) => setM(() {
                              overrideEndTime = v;
                              if (!v) manualEndTime = null;
                            }),
                      activeColor: Theme.of(ctx).colorScheme.primary,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: (!overrideEndTime || !manualUnlocked)
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Encerramento (manual)',
                                prefixIcon: const Icon(Icons.edit_calendar_outlined),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: Row(children: [
                                Expanded(
                                  child: Text(
                                    (manualEndTime == null) ? 'Selecione…' : fmt(manualEndTime!),
                                    style: Theme.of(ctx).textTheme.bodyMedium,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () async {
                                    final picked = await pickManualEnd(ctx);
                                    if (picked == null) return;
                                    setM(() => manualEndTime = picked);
                                  },
                                  icon: const Icon(Icons.calendar_month),
                                  label: const Text('Alterar'),
                                ),
                              ]),
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: minBidCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Lance inicial (R\$)',
                        prefixIcon: const Icon(Icons.monetization_on_outlined),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        helperText: 'Fixo em R\u00a0100,00',
                      ),
                      enabled: false,
                      readOnly: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => ctx.pop(false),
                            child: const Text('Cancelar'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              final now = DateTime.now();
                              final chosenEnd = (overrideEndTime && manualUnlocked && manualEndTime != null) ? manualEndTime! : computedEndAt;
                              if (!chosenEnd.isAfter(now.add(const Duration(minutes: 1)))) {
                                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Defina um horário de encerramento no futuro.')));
                                return;
                              }
                              ctx.pop(true);
                            },
                            child: const Text('Confirmar'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );

    if (result != true) return;

    // Lance inicial é sempre 100 (ignora input)
    double minBid = 100.0;
    final endTime = (overrideEndTime && manualUnlocked && manualEndTime != null) ? manualEndTime! : computedEndAt;

    try {
      final partsMap = {for (final p in state.parts) p.id: p};
      final selected = _selectedPartIds.map((id) => partsMap[id]).whereType<Part>().toList(growable: false);
      for (final p in selected) {
          final auction = Auction(
          id: '',
          title: 'Leilão: ${p.title}',
          description: p.description,
            currentBid: minBid,
          endTime: endTime,
          imageUrl: p.imageUrl,
          sellerName: p.sellerName,
            bidCount: 0,
            partId: p.id,
            marketPrice: p.price,
        );
        await state.addAuction(auction);
      }
      if (mounted) {
        setState(() {
          _selectedPartIds.clear();
          _selectingForAuction = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Leilão criado para ${selected.length} peça(s).')));
      }
    } catch (e) {
      debugPrint('Failed to create auctions: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao criar leilões.')));
      }
    }
  }
}

