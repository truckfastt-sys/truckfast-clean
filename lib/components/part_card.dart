import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/components/animated_pressable.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:truckfastapp/components/quantity_selector.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/config/branding.dart';

class PartCard extends StatefulWidget {
  final Part part;
  final VoidCallback onTap;
  final bool showQuantityActions;
  final GlobalKey? cartIconKey;
    // Admin selection support
    final bool selectable;
    final bool selected;
    final ValueChanged<bool>? onSelectedChanged;
  // Favorites
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;

  const PartCard({
    super.key,
    required this.part,
    required this.onTap,
    this.showQuantityActions = false,
    this.cartIconKey,
      this.selectable = false,
      this.selected = false,
      this.onSelectedChanged,
      this.isFavorite = false,
      this.onToggleFavorite,
  });

  @override
  State<PartCard> createState() => _PartCardState();
}

class _PartCardState extends State<PartCard> {
  int _qty = 1;
  final GlobalKey _flyStartKey = GlobalKey();
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    final onCardTap = widget.selectable
        ? () => widget.onSelectedChanged?.call(!widget.selected)
        : widget.onTap;

    final borderColor = _hovered
        ? Theme.of(context).colorScheme.secondary.withValues(alpha: 0.6)
        : Theme.of(context).colorScheme.outline.withValues(alpha: 0.4);

    // Compute real-time availability considering items already in cart
    int? totalStock;
    int remainingAvail = 999999;
    bool unlimited = false;
    bool outOfStock = false;
    try {
      final app = context.read<AppState>();
      totalStock = widget.part.stock;
      remainingAvail = app.availableFor(widget.part);
      unlimited = totalStock == null;
      outOfStock = !unlimited && remainingAvail <= 0;
    } catch (_) {
      totalStock = widget.part.stock;
      unlimited = totalStock == null;
      outOfStock = (totalStock ?? 1) <= 0;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedPressable(
        onTap: onCardTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: borderColor),
          ),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image Section
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(tag: 'part-${widget.part.id}', child: AppImage(imageUrl: widget.part.imageUrl, fit: BoxFit.cover)),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Theme.of(context).colorScheme.surface.withValues(alpha: 0.0),
                            Theme.of(context).colorScheme.surface.withValues(alpha: 0.08),
                            Theme.of(context).colorScheme.surface.withValues(alpha: 0.18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (widget.selectable)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(AppRadius.full),
                          border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.6)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            widget.selected ? Icons.check_circle : Icons.radio_button_unchecked,
                            color: widget.selected
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outline,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  if (!widget.selectable)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(AppRadius.full),
                          border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.6)),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.full),
                          onTap: widget.onToggleFavorite,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              widget.isFavorite ? Icons.favorite : Icons.favorite_border,
                              size: 18,
                              color: widget.isFavorite
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).colorScheme.secondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        widget.part.conditionLabel,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  // Out of stock ribbon
                  if (outOfStock)
                    Positioned.fill(
                      child: Container(
                        alignment: Alignment.center,
                        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.35),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.error,
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text(
                            'Indisponível',
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.onError,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ),
                    ),
                   if (!widget.selectable && !outOfStock)
                     Positioned(
                       right: 8,
                       bottom: 8,
                       child: Tooltip(
                         message: 'Comprar',
                         child: SizedBox(
                           width: 36,
                           height: 36,
                           child: AnimatedPressable(
                             key: _flyStartKey,
                             onTap: _handleAddToCart,
                             child: DecoratedBox(
                               decoration: BoxDecoration(
                                 color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
                                 borderRadius: BorderRadius.circular(AppRadius.full),
                                 border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.6)),
                               ),
                               child: Center(
                                 child: Icon(
                                   Icons.add_shopping_cart_outlined,
                                   size: 20,
                                   color: Theme.of(context).colorScheme.secondary,
                                 ),
                               ),
                             ),
                           ),
                         ),
                       ),
                     ),
                ],
              ),
            ),
            
            // Info Section
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.part.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    currencyFormat.format(widget.part.price),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.storefront_outlined,
                        size: 14,
                        color: Theme.of(context).textTheme.bodySmall?.color,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          Branding.marketplaceSellerDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Builder(builder: (context) {
                    final Color textColor = outOfStock
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).textTheme.bodySmall?.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
                    return Row(children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 14,
                        color: outOfStock ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.secondary,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          unlimited
                              ? 'Estoque: Ilimitado'
                              : (outOfStock ? 'Sem estoque' : 'Estoque: $remainingAvail'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: textColor),
                        ),
                      ),
                    ]);
                  }),
                  if (widget.showQuantityActions) ...[
                    const SizedBox(height: 8),
                    if (!outOfStock)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: QuantitySelector(
                          initial: _qty,
                          min: 1,
                          max: _maxAvailable(context),
                          onChanged: (v) => setState(() => _qty = v),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(children: [
                          Icon(Icons.error_outline, size: 14, color: Theme.of(context).colorScheme.error),
                          const SizedBox(width: 6),
                          Text('Indisponível', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.error)),
                        ]),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  }

  int? _maxAvailable(BuildContext context) {
    try {
      final app = context.read<AppState>();
      final avail = app.availableFor(widget.part);
      return widget.part.stock == null ? null : avail;
    } catch (_) {
      return widget.part.stock;
    }
  }

  Future<void> _handleAddToCart() async {
    try {
      final app = context.read<AppState>();
      final avail = app.availableFor(widget.part);
      debugPrint('[cart] tap add -> id=${widget.part.id} desired=$_qty avail=$avail stock=${widget.part.stock}');
      if (widget.part.stock != null && avail <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sem estoque disponível.')));
        return;
      }
      final desired = _qty;
      final addable = widget.part.stock == null ? desired : (desired > avail ? avail : desired);
      if (addable <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Quantidade ajustada. Disponível: $avail')));
        setState(() => _qty = avail > 0 ? avail : 1);
        return;
      }
      final added = app.addToCart(widget.part, addable);
      debugPrint('[cart] added=${added} nowCount=${app.cartCount}');
      if (added <= 0) return;
      if (widget.cartIconKey != null) {
        await _runFlyAnimation(widget.cartIconKey!);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Adicionado x$added ao carrinho.'),
        action: SnackBarAction(
          label: 'Pagar',
          onPressed: () {
            final total = widget.part.price * added;
            context.push('/checkout', extra: {
              'title': widget.part.title,
              'total': total,
              'quantity': added,
              'partId': widget.part.id,
            });
          },
        ),
      ));
    } catch (e) {
      debugPrint('Add to cart failed: $e');
    }
  }

  Future<void> _runFlyAnimation(GlobalKey targetKey) async {
    try {
      final overlay = Overlay.of(context);
      final startBox = _flyStartKey.currentContext?.findRenderObject() as RenderBox?;
      final start = startBox?.localToGlobal(Offset(startBox.size.width / 2, startBox.size.height / 2)) ?? Offset.zero;
      final endBox = targetKey.currentContext?.findRenderObject() as RenderBox?;
      if (endBox == null) return;
      final end = endBox.localToGlobal(Offset(endBox.size.width / 2, endBox.size.height / 2));

      final entry = OverlayEntry(builder: (ctx) {
        return _FlyDot(start: start, end: end);
      });
      overlay.insert(entry);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      entry.remove();
    } catch (e) {
      debugPrint('fly animation failed: $e');
    }
  }
}

class _FlyDot extends StatefulWidget {
  final Offset start;
  final Offset end;
  const _FlyDot({required this.start, required this.end});

  @override
  State<_FlyDot> createState() => _FlyDotState();
}

class _FlyDotState extends State<_FlyDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  late final Animation<double> _curve = CurvedAnimation(parent: _c, curve: Curves.easeInOutCubic);

  @override
  void initState() {
    super.initState();
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        final t = _curve.value;
        final x = widget.start.dx + (widget.end.dx - widget.start.dx) * t;
        final y = widget.start.dy + (widget.end.dy - widget.start.dy) * t;
        return Positioned(
          left: x,
          top: y,
          child: Opacity(
            opacity: 1 - (t * 0.6),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
      },
    );
  }
}
