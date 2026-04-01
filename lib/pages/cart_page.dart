import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:truckfastapp/components/quantity_selector.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/theme.dart';

class CartPage extends StatefulWidget {
  const CartPage({super.key});

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  // Cache de peças buscadas diretamente do backend quando não presentes em app.parts
  final Map<String, Part> _fetchedParts = <String, Part>{};
  bool _loggedOnce = false;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final items = app.cartItems;
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    // Build a lookup of parts by id from current state list
    final partsMap = {for (final p in app.parts) p.id: p};

    // Disparar buscas para ids ausentes
    for (final id in items.keys) {
      if (!partsMap.containsKey(id) && !_fetchedParts.containsKey(id)) {
        _tryFetch(app, id);
      }
    }

    List<_CartEntry> entries;
    try {
      entries = items.entries
          .map((e) => _CartEntry(part: partsMap[e.key] ?? _fetchedParts[e.key], qty: e.value))
          .where((e) => e.part != null)
          .cast<_CartEntry>()
          .toList(growable: false);
      if (!_loggedOnce) {
        _loggedOnce = true;
        debugPrint('[cart] build CartPage items=${items.length} entries=${entries.length} knownParts=${partsMap.length} fetched=${_fetchedParts.length}');
      }
    } catch (e, st) {
      debugPrint('CartPage: failed to build entries from cartItems: $e\n$st');
      entries = const <_CartEntry>[];
    }

    final totalQty = entries.fold<int>(0, (a, b) => a + b.qty);
    final totalPrice = entries.fold<double>(0, (a, b) => a + (b.part!.price * b.qty));

    final isEmpty = items.isEmpty || entries.isEmpty;

    return Scaffold(
      appBar: const BackAppBar(title: Text('Carrinho')),
      body: isEmpty
          ? _EmptyCart()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 140),
              children: [
                for (final it in entries)
                  _CartItemTile(
                    part: it.part!,
                    qty: it.qty,
                    onQtyChanged: (v) => context.read<AppState>().setCartQty(it.part!, v),
                    onRemove: () => context.read<AppState>().removeFromCart(it.part!.id),
                  ),
                const SizedBox(height: 12),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Resumo', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Row(children: [
                        Text('Itens', style: Theme.of(context).textTheme.bodyMedium),
                        const Spacer(),
                        Text('$totalQty', style: Theme.of(context).textTheme.bodyMedium),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Text('Total', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const Spacer(),
                        Text(currency.format(totalPrice),
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 4),
                      Text('Frete e impostos calculados após seus dados de NF/envio.', style: Theme.of(context).textTheme.labelSmall),
                    ]),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.25))),
                ),
                child: Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => context.read<AppState>().clearCart(),
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: const Text('Limpar carrinho'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: totalQty == 0
                          ? null
                          : () {
                              context.push('/checkout', extra: {
                                'title': 'Carrinho (${entries.length} item${entries.length > 1 ? 's' : ''})',
                                'total': totalPrice,
                                'quantity': totalQty,
                              });
                            },
                      icon: const Icon(Icons.shopping_cart_checkout),
                      label: const Text('Finalizar compra'),
                    ),
                  ),
                ]),
              ),
            ),
    );
  }

  Future<void> _tryFetch(AppState app, String id) async {
    try {
      debugPrint('[cart] fetch missing part id=$id');
      final p = await app.fetchPartById(id);
      if (!mounted) return;
      if (p != null) {
        setState(() => _fetchedParts[id] = p);
      } else {
        debugPrint('[cart] fetch result null for id=$id');
      }
    } catch (e) {
      debugPrint('[cart] fetchPartById failed for id=$id: $e');
    }
  }
}

class _CartItemTile extends StatelessWidget {
  const _CartItemTile({required this.part, required this.qty, required this.onQtyChanged, required this.onRemove});
  final Part part;
  final int qty;
  final ValueChanged<int> onQtyChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final itemTotal = part.price * qty;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: SizedBox(width: 72, height: 72, child: AppImage(imageUrl: part.imageUrl, fit: BoxFit.cover)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(part.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(currency.format(part.price), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Row(children: [
                QuantitySelector(
                  initial: qty,
                  min: 1,
                  max: part.stock,
                  onChanged: onQtyChanged,
                ),
                const Spacer(),
                Text(currency.format(itemTotal), style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              ]),
              if (part.stock == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: [
                    Icon(Icons.error_outline, size: 16, color: Theme.of(context).colorScheme.error),
                    const SizedBox(width: 4),
                    Expanded(child: Text('Sem estoque', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.error))),
                  ]),
                ),
            ]),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Remover',
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline),
          ),
        ]),
      ),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.shopping_cart_outlined, size: 56, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text('Seu carrinho está vazio', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('Adicione itens no Marketplace para continuar.', style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => context.go('/marketplace'),
            icon: const Icon(Icons.storefront_outlined),
            label: const Text('Ir ao Marketplace'),
          ),
        ]),
      ),
    );
  }
}

class _CartEntry {
  final Part? part;
  final int qty;
  _CartEntry({required this.part, required this.qty});
}
