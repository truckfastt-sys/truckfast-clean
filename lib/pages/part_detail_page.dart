import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/theme.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:truckfastapp/components/quantity_selector.dart';
import 'package:truckfastapp/config/branding.dart';

class PartDetailPage extends StatefulWidget {
  final String partId;
  const PartDetailPage({super.key, required this.partId});

  @override
  State<PartDetailPage> createState() => _PartDetailPageState();
}

class _PartDetailPageState extends State<PartDetailPage> {
  int _qty = 1;
  bool _precachedImage = false;
  String? _precachedForId;

  Part _findPartOrThrowFrom(List<Part> list) {
    final part = list.firstWhere((p) => p.id == widget.partId, orElse: () => throw Exception('Part not found'));
    return part;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    late final Part part;
    try {
      part = _findPartOrThrowFrom(state.parts);
    } catch (e) {
      debugPrint('Part not found for id=${widget.partId}: $e');
      return Scaffold(
        appBar: AppBar(title: const Text('Peça')),
        body: Center(
          child: Text('Peça não encontrada', style: Theme.of(context).textTheme.titleMedium),
        ),
      );
    }

    // Debug: log opened part details (helps confirm image source)
    try {
      final url = part.imageUrl;
      final short = url.isEmpty ? '(empty)' : (url.length > 120 ? url.substring(0, 120) + '…' : url);
      debugPrint('PartDetail(open): id=${part.id} title="${part.title}" imageUrl=$short');
    } catch (_) {}

    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    // Try to precache the hero image once to avoid jank on first frame
    if (!_precachedImage || _precachedForId != part.id) {
      _precachedForId = part.id;
      _precacheImage(part.imageUrl);
    }

    // Availability considering items in cart as well
    final int? totalStock = part.stock;
    final int remainingAvail = state.availableFor(part);
    final bool unlimited = totalStock == null;
    final bool outOfStock = !unlimited && remainingAvail <= 0;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 280,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                debugPrint('[PartDetail] Back arrow tapped -> pop()');
                try {
                  context.pop();
                } catch (e) {
                  debugPrint('[PartDetail] pop error: $e');
                }
              },
            ),
            actions: [
              if (state.adminMode)
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'edit') {
                      context.push('/admin/parts/edit/${part.id}');
                    } else if (value == 'delete') {
                      _confirmDelete(context, state, part.id);
                    } else if (value == 'feature') {
                      try {
                        await context.read<AppState>().setFeaturedPart(part.id);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Definido como Promoção do dia.')));
                            // Leva o usuário para a Home para visualizar a seção "Promoção do dia"
                            try {
                              context.read<AppState>().switchToMainTab(0);
                            } catch (_) {}
                            try {
                              context.go('/');
                            } catch (e) {
                              debugPrint('navigate to home failed: $e');
                            }
                        }
                      } catch (e) {
                        debugPrint('setFeatured failed: $e');
                        if (mounted) {
                          final msg = e.toString().toLowerCase();
                          final friendly = msg.contains('permission-denied') || msg.contains('insufficient permissions')
                              ? 'Sem permissão para definir promoção. Ative o Modo Admin e ajuste as regras do Firebase (app_config/daily_deal).'
                              : 'Falha ao definir promoção. Tente novamente.';
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendly)));
                        }
                      }
                    } else if (value == 'unfeature') {
                      try {
                        await context.read<AppState>().clearFeatured();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Promoção do dia removida.')));
                        }
                      } catch (e) {
                        debugPrint('clearFeatured failed: $e');
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao remover promoção.')));
                        }
                      }
                    }
                  },
                  itemBuilder: (context) {
                    final isThisFeatured = context.read<AppState>().isFeatured(part.id);
                    return [
                      const PopupMenuItem(value: 'edit', child: Text('Editar')),
                      const PopupMenuItem(value: 'delete', child: Text('Excluir')),
                      const PopupMenuDivider(),
                      if (!isThisFeatured)
                        const PopupMenuItem(value: 'feature', child: Text('Marcar como Promoção do dia'))
                      else
                        const PopupMenuItem(value: 'unfeature', child: Text('Remover Promoção do dia')),
                    ];
                  },
                  icon: const Icon(Icons.more_vert),
                ),
              Builder(builder: (context) {
                final isFav = state.isFavoritePart(part.id);
                return IconButton(
                  onPressed: () => context.read<AppState>().toggleFavoritePart(part.id),
                  icon: Icon(
                    isFav ? Icons.favorite : Icons.favorite_border,
                    color: isFav ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.secondary,
                  ),
                );
              }),
              const SizedBox(width: 8),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(tag: 'part-${part.id}', child: AppImage(imageUrl: part.imageUrl, fit: BoxFit.cover)),
                  if (outOfStock)
                    Positioned.fill(
                      child: Container(
                        alignment: Alignment.center,
                        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.35),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.error,
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text('Indisponível', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onError, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 16,
                    left: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(AppRadius.full),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.inventory_2_outlined, size: 16),
                          const SizedBox(width: 6),
                          Text(part.conditionLabel, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(part.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.storefront_outlined, color: Theme.of(context).colorScheme.secondary, size: 18),
                      const SizedBox(width: 6),
                      Expanded(child: Text(Branding.marketplaceSellerDisplay, style: Theme.of(context).textTheme.bodyMedium)),
                      const SizedBox(width: 8),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.local_offer, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 8),
                        Text('Preço', style: Theme.of(context).textTheme.bodyMedium),
                        const Spacer(),
                        Text(currency.format(part.price), style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Builder(builder: (context) {
                    final int? maxAvail = part.stock == null ? null : remainingAvail;
                    final bool hasLimit = maxAvail != null;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!outOfStock)
                          Row(
                            children: [
                              Text('Quantidade', style: Theme.of(context).textTheme.bodyMedium),
                              const Spacer(),
                              QuantitySelector(
                                initial: _qty,
                                min: 1,
                                max: maxAvail,
                                onChanged: (v) => setState(() => _qty = v),
                              ),
                            ],
                          )
                        else
                          Row(
                            children: [
                              Icon(Icons.error_outline, size: 18, color: Theme.of(context).colorScheme.error),
                              const SizedBox(width: 8),
                              Text('Sem estoque', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        if (hasLimit && !outOfStock) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(Icons.inventory_2_outlined, size: 16, color: Theme.of(context).colorScheme.secondary),
                              const SizedBox(width: 6),
                              Text('Disponível: $maxAvail', style: Theme.of(context).textTheme.labelSmall),
                            ],
                          ),
                        ],
                      ],
                    );
                  }),
                  const SizedBox(height: 16),
                  Text('Descrição', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text(part.description, style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: outOfStock
                    ? null
                    : () {
                        var q = _qty;
                        if (part.stock != null && q > remainingAvail) q = remainingAvail;
                        final total = part.price * q;
                        context.push('/checkout', extra: {
                          'title': part.title,
                          'total': total,
                          'quantity': q,
                          'imageUrl': part.imageUrl,
                          'partId': part.id,
                        });
                      },
                icon: Icon(Icons.shopping_cart_checkout, color: Theme.of(context).colorScheme.onPrimary),
                label: Text(outOfStock ? 'Indisponível' : 'Comprar agora'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // _showSuccess was unused; removed to keep analyzer clean.

  void _confirmDelete(BuildContext pageContext, AppState state, String id) {
    bool isLoading = false;
    String? errorMsg;
    showModalBottomSheet(
      context: pageContext,
      backgroundColor: Theme.of(pageContext).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setM) {
          Future<void> _handleDelete() async {
            if (isLoading) return;
            setM(() => isLoading = true);
            debugPrint('UI: deleting part id=$id ...');
            try {
              await state.deletePart(id);
              if (!mounted) return;
              // 1) fecha o bottom sheet (usar o contexto do sheet)
              Navigator.of(sheetContext).pop();
              // 2) volta a página de detalhe (usar o contexto da página, não o do sheet)
              pageContext.pop();
              ScaffoldMessenger.of(pageContext).showSnackBar(const SnackBar(content: Text('Anúncio excluído.')));
            } catch (e) {
              debugPrint('Falha ao excluir anúncio $id: $e');
              // Mostra erro inline e libera o botão novamente
              final msg = e.toString();
              final isPermission = msg.toLowerCase().contains('permission-denied') || msg.toLowerCase().contains('insufficient permissions');
              setM(() {
                isLoading = false;
                errorMsg = isPermission
                    ? 'Sem permissão para excluir este anúncio. Ative o Modo Admin ou ajuste as regras do Firebase.'
                    : 'Falha ao excluir. Tente novamente.';
              });
            } finally {
              if (mounted) setM(() => isLoading = false);
            }
          }
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.delete_outline, color: Theme.of(sheetContext).colorScheme.error, size: 40),
              const SizedBox(height: 8),
              Text('Excluir este anúncio?', style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Icon(Icons.error_outline, size: 16, color: Theme.of(sheetContext).colorScheme.error),
                  const SizedBox(width: 6),
                  Expanded(child: Text(errorMsg!, style: Theme.of(sheetContext).textTheme.labelSmall?.copyWith(color: Theme.of(sheetContext).colorScheme.error)))
                ]),
              ],
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.of(sheetContext).pop(), child: const Text('Cancelar'))),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: isLoading ? null : _handleDelete,
                    child: isLoading
                        ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(Theme.of(sheetContext).colorScheme.onPrimary))),
                            const SizedBox(width: 8),
                            const Text('Excluindo...'),
                          ])
                        : const Text('Excluir'),
                  ),
                ),
              ]),
            ]),
          );
        },
      ),
    );
  }

  void _precacheImage(String url) {
    try {
      if (url.isEmpty) return;
      if (url.startsWith('http://') || url.startsWith('https://')) {
        precacheImage(NetworkImage(url), context).then((_) => setState(() => _precachedImage = true));
      } else if (!url.startsWith('data:image')) {
        precacheImage(AssetImage(url), context).then((_) => setState(() => _precachedImage = true));
      }
    } catch (e) {
      debugPrint('precache image failed: $e');
    }
  }
}
