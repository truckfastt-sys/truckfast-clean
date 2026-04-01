import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:truckfastapp/components/auction_card.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/skeleton_list.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:truckfastapp/services/order_repository.dart';
import 'package:truckfastapp/models/order.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class MyBidsPage extends StatelessWidget {
  const MyBidsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final uid = state.currentUser.id;
    final loading = state.auctionsLoading && state.auctions.isEmpty;
    // Exibe todos os leilões onde o usuário já deu algum lance (ganhando ou perdendo)
    final myIds = state.myBidAuctionIds;
    // Inclui também fallback por lastBidderId para robustez caso leitura de bids falhe por regras
    final myBidAuctions = state.auctions
        .where((a) => myIds.contains(a.id) || a.lastBidderId == uid)
        .toList(growable: false);
    // Ordena: ativos primeiro, depois encerrados; dentro de cada grupo, mais recentes primeiro
    myBidAuctions.sort((a, b) {
      final aEnded = a.isEnded ? 1 : 0;
      final bEnded = b.isEnded ? 1 : 0;
      if (aEnded != bEnded) return aEnded - bEnded;
      return b.endTime.compareTo(a.endTime);
    });
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    return Scaffold(
      appBar: const BackAppBar(title: Text('Meus Lances')),
      body: StreamBuilder<List<OrderInfo>>(
        stream: OrderRepository(FirebaseFirestore.instance).streamMine(limit: 100),
        builder: (context, orderSnap) {
          final orders = orderSnap.data ?? const <OrderInfo>[];
          final auctionOrders = orders.where((o) => (o.auctionId ?? '').trim().isNotEmpty).toList(growable: false);
          final orderByAuctionId = <String, OrderInfo>{for (final o in auctionOrders) o.auctionId!.trim(): o};
          bool isFinalPayment(OrderInfo o) {
            final s = (o.paymentStatus ?? '').trim().toLowerCase();
            return s == 'confirmed' || s == 'paid' || s == 'approved' || s == 'completed';
          }

          return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(children: [
                Icon(Icons.gavel, size: 18, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                if (loading)
                  const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  Text('${myBidAuctions.length} leilão(ões) com seus lances', style: Theme.of(context).textTheme.labelMedium),
              ]),
            ),
          ),

          if (loading)
            const SkeletonList(itemCount: 4, itemHeight: 320),
          if (!loading && myBidAuctions.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: EmptyState(
                  icon: Icons.gavel_outlined,
                  title: 'Você ainda não deu lances',
                  message: 'Participe dos leilões e acompanhe aqui se está ganhando ou perdendo.',
                ),
              ),
            ),

          if (!loading && myBidAuctions.isNotEmpty)
            SliverList.separated(
              itemBuilder: (context, index) {
                final a = myBidAuctions[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 320,
                        child: AuctionCard(
                          auction: a,
                          onTap: () => context.push('/auction/${a.id}'),
                          isFavorite: state.isFavoriteAuction(a.id),
                          onToggleFavorite: () => context.read<AppState>().toggleFavoriteAuction(a.id),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Status + Ação de compra quando encerrado e você é o vencedor
                      Builder(builder: (context) {
                        final ended = a.isEnded;
                        if (ended) {
                          final won = a.lastBidderId == uid;
                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.4)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Icon(won ? Icons.emoji_events : Icons.cancel_outlined, color: won ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(won ? 'Você venceu este leilão' : 'Você não venceu este leilão', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                                  ),
                                ]),
                                if (won) ...[
                                  const SizedBox(height: 8),
                                  Row(children: [
                                    Expanded(
                                      child: Builder(
                                        builder: (context) {
                                          final o = orderByAuctionId[a.id];
                                          final isFinalized = o != null && isFinalPayment(o);
                                          if (isFinalized) {
                                            return OutlinedButton.icon(
                                              onPressed: () {
                                                showModalBottomSheet(
                                                  context: context,
                                                  showDragHandle: true,
                                                  isScrollControlled: true,
                                                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
                                                  builder: (_) => OrderDetailsSheet(order: o),
                                                );
                                              },
                                              icon: const Icon(Icons.verified),
                                              label: const Text('Ver compra'),
                                            );
                                          }
                                          return FilledButton.icon(
                                            onPressed: () {
                                              context.pushNamed('pixPay', extra: {
                                                'title': 'Leilão • ${a.title}',
                                                'total': a.currentBid,
                                                'quantity': 1,
                                                'imageUrl': a.imageUrl,
                                                'auctionId': a.id,
                                                if ((o?.id ?? '').isNotEmpty) 'orderId': o!.id,
                                                 // Propaga partId para permitir baixa de estoque automática
                                                 if ((a.partId ?? '').isNotEmpty) 'partId': a.partId,
                                              });
                                            },
                                            icon: const Icon(Icons.qr_code_2),
                                            label: Text(((o?.paymentStatus ?? '').trim().isNotEmpty) ? 'Continuar pagamento Pix (${currency.format(a.currentBid)})' : 'Pagar via Pix (${currency.format(a.currentBid)})'),
                                          );
                                        },
                                      ),
                                    ),
                                  ]),
                                ],
                              ],
                            ),
                          );
                        } else {
                          // Enquanto ainda está ocorrendo
                          final winning = a.lastBidderId == uid;
                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.25)),
                            ),
                            child: Row(children: [
                              Icon(winning ? Icons.leaderboard : Icons.trending_down, color: winning ? Theme.of(context).colorScheme.secondary : Theme.of(context).colorScheme.error),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  winning ? 'Você está liderando. Acompanhe até o encerramento.' : 'Você está perdendo. Dê um lance maior para liderar.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                              if (!winning)
                                OutlinedButton.icon(
                                  onPressed: () => context.push('/auction/${a.id}'),
                                  icon: const Icon(Icons.add_circle_outline),
                                  label: const Text('Cobrir lance'),
                                ),
                            ]),
                          );
                        }
                      }),
                    ],
                  ),
                );
              },
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemCount: myBidAuctions.length,
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      );
        },
      ),
    );
  }
}

/// Bottom sheet with details of an [OrderInfo].
///
/// Used in "Meus Lances" to display the purchase created after winning an auction.
class OrderDetailsSheet extends StatelessWidget {
  const OrderDetailsSheet({super.key, required this.order});
  final OrderInfo order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final df = DateFormat('dd/MM/yyyy HH:mm', 'pt_BR');
    final o = order;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Detalhes da compra', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          _OrderDetailsRow(label: 'Pedido', value: o.orderTitle),
          if ((o.orderNumber ?? '').isNotEmpty) _OrderDetailsRow(label: 'Número', value: o.orderNumber!),
          _OrderDetailsRow(label: 'Data', value: df.format(o.createdAt)),
          _OrderDetailsRow(label: 'Quantidade', value: o.quantity.toString()),
          _OrderDetailsRow(label: 'Total', value: 'R\$ ${o.total.toStringAsFixed(2)}'),
          const Divider(height: 28),
          Text('Pagamento', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _OrderDetailsRow(label: 'Tipo', value: o.paymentType ?? '—'),
          _OrderDetailsRow(label: 'Método', value: o.paymentLabel ?? '—'),
          if ((o.paymentStatus ?? '').isNotEmpty) _OrderDetailsRow(label: 'Status', value: _paymentStatusLabel(o.paymentStatus!)),
          const Divider(height: 28),
          Text('Dados do comprador', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _OrderDetailsRow(label: 'Nome/Razão', value: o.nomeRazao),
          _OrderDetailsRow(label: 'CPF/CNPJ', value: o.cpfCnpj),
          _OrderDetailsRow(label: 'Telefone', value: o.telefone),
          const Divider(height: 28),
          Text('Envio', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _OrderDetailsRow(
            label: 'Endereço',
            value: '${o.endereco}, ${o.numero}${(o.complemento ?? '').trim().isEmpty ? '' : ' - ${o.complemento}'}',
          ),
          _OrderDetailsRow(label: 'Bairro', value: o.bairro),
          _OrderDetailsRow(label: 'Cidade/UF', value: '${o.cidade} / ${o.estado}'),
          _OrderDetailsRow(label: 'CEP', value: o.cep),
          _OrderDetailsRow(label: 'Status do envio', value: _shippingStatusLabel(o.shippingStatus)),
          if ((o.trackingCode ?? '').trim().isNotEmpty) _OrderDetailsRow(label: 'Rastreio', value: o.trackingCode!.trim()),
          if (o.shippingCost != null) _OrderDetailsRow(label: 'Frete', value: 'R\$ ${o.shippingCost!.toStringAsFixed(2)}'),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  static String _paymentStatusLabel(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return '—';
    if (s.contains('confirm') || s.contains('paid') || s.contains('pago')) return 'Pago/Confirmado';
    if (s.contains('await') || s.contains('pend') || s.contains('aguard')) return 'Aguardando pagamento';
    if (s.contains('cancel')) return 'Cancelado';
    return raw;
  }

  static String _shippingStatusLabel(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    if (s.isEmpty) return '—';
    switch (s) {
      case 'aguardando_envio':
        return 'Aguardando envio';
      case 'postado':
        return 'Postado';
      case 'em_transporte':
        return 'Em transporte';
      case 'entregue':
        return 'Entregue';
      default:
        return raw!;
    }
  }
}

class _OrderDetailsRow extends StatelessWidget {
  const _OrderDetailsRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 120,
          child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(value, style: theme.textTheme.bodyMedium, softWrap: true)),
      ]),
    );
  }
}
