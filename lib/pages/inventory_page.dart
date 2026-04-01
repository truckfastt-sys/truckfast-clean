import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/services/part_repository.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/theme.dart';

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key, this.embedded = false});

  /// When true, builds only the page body without a Scaffold/AppBar,
  /// so it can be embedded inside tabs.
  final bool embedded;

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  late final PartRepository _repo;

  @override
  void initState() {
    super.initState();
    _repo = PartRepository(FirebaseFirestore.instance);
  }

  @override
  Widget build(BuildContext context) {
    final auth = fb_auth.FirebaseAuth.instance;
    final uid = auth.currentUser?.uid;
    final isAdminMode = context.watch<AppState>().adminMode && context.read<AppState>().currentUser.isAdmin;
    if (uid == null || !isAdminMode) {
      final locked = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_outline, size: 48, color: Theme.of(context).colorScheme.secondary),
            const SizedBox(height: 8),
            Text('Acesso restrito', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text('Ative o Modo Admin no seu perfil para gerenciar o estoque.', textAlign: TextAlign.center),
          ]),
        ),
      );
      if (widget.embedded) return locked;
      return Scaffold(appBar: const BackAppBar(title: Text('Controle de estoque')), body: locked);
    }

    final body = StreamBuilder<List<Part>>(
        stream: _repo.streamPartsByOwner(ownerId: uid, limit: 500),
        builder: (context, snapshot) {
          final parts = snapshot.data ?? const <Part>[];
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (parts.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.inventory_2_outlined, size: 56, color: Theme.of(context).colorScheme.secondary),
                  const SizedBox(height: 8),
                  Text('Você ainda não tem anúncios.', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('Crie um anúncio para gerenciar estoque aqui.', style: Theme.of(context).textTheme.bodyMedium),
                ]),
              ),
            );
          }

          // Compute totals ignoring unlimited stock (null)
          final totalQty = parts.fold<int>(0, (sum, p) => sum + (p.stock ?? 0));
          final totalValue = parts.fold<double>(0, (sum, p) {
            final q = p.stock ?? 0;
            return sum + (q > 0 ? (p.price * q) : 0);
          });

          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: _InventorySummaryBar(totalQty: totalQty, totalValue: totalValue),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemBuilder: (context, i) => _InventoryItemTile(part: parts[i], repo: _repo),
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemCount: parts.length,
              ),
            ),
          ]);
        },
      );

    if (widget.embedded) return body;
    return Scaffold(appBar: const BackAppBar(title: Text('Controle de estoque')), body: body);
  }
}

class _InventoryItemTile extends StatefulWidget {
  const _InventoryItemTile({required this.part, required this.repo});
  final Part part;
  final PartRepository repo;

  @override
  State<_InventoryItemTile> createState() => _InventoryItemTileState();
}

class _InventoryItemTileState extends State<_InventoryItemTile> {
  late final TextEditingController _ctrl;
  bool _saving = false;
  bool _unlimited = false;

  @override
  void initState() {
    super.initState();
    _unlimited = widget.part.stock == null;
    _ctrl = TextEditingController(text: widget.part.stock?.toString() ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final stock = widget.part.stock;
    final out = stock != null && stock <= 0;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: SizedBox(width: 64, height: 64, child: AppImage(imageUrl: widget.part.imageUrl, fit: BoxFit.cover)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.part.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(currency.format(widget.part.price), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Row(children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 16,
                  color: out ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.secondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _unlimited ? 'Ilimitado' : 'Estoque atual: ${stock ?? 0}',
                    style: Theme.of(context).textTheme.labelSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
              ]),
            ]),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(children: [
                  Switch(
                    value: _unlimited,
                    onChanged: _saving
                        ? null
                        : (v) {
                            setState(() => _unlimited = v);
                            if (v) _ctrl.clear();
                          },
                  ),
                  const SizedBox(width: 6),
                  Text('Ilimitado', style: Theme.of(context).textTheme.labelSmall),
                ]),
                const SizedBox(height: 6),
                if (!_unlimited)
                  Row(children: [
                    _IncDecButton(icon: Icons.remove, onTap: _saving ? null : () => _inc(-1)),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: _ctrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: '0',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onSubmitted: (_) => _save(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _IncDecButton(icon: Icons.add, onTap: _saving ? null : () => _inc(1)),
                  ]),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Salvando…' : 'Salvar'),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  void _inc(int d) {
    final current = int.tryParse(_ctrl.text.trim());
    final next = (current ?? 0) + d;
    _ctrl.text = next < 0 ? '0' : next.toString();
    setState(() {});
  }

  Future<void> _save() async {
    try {
      setState(() => _saving = true);
      final newStock = _unlimited ? null : int.tryParse(_ctrl.text.trim()) ?? 0;
      await widget.repo.setStock(id: widget.part.id, stock: newStock);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Estoque atualizado.')));
      }
    } catch (e) {
      debugPrint('Inventory: save stock failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao salvar estoque.')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _IncDecButton extends StatelessWidget {
  const _IncDecButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 34,
      height: 34,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.35)),
          ),
          child: Center(child: Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary)),
        ),
      ),
    );
  }
}

class _InventorySummaryBar extends StatelessWidget {
  const _InventorySummaryBar({required this.totalQty, required this.totalValue});
  final int totalQty;
  final double totalValue;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant);
    final valueStyle = Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Expanded(
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
              child: Icon(Icons.inventory_2_outlined, color: cs.primary, size: 18),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Qtd total de peças', style: labelStyle),
              Text('$totalQty', style: valueStyle),
            ]),
          ]),
        ),
        Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: cs.secondary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
              child: Icon(Icons.attach_money, color: cs.secondary, size: 18),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Valor total em estoque', style: labelStyle),
              Text(currency.format(totalValue), style: valueStyle),
            ]),
          ]),
        ),
      ]),
    );
  }
}
