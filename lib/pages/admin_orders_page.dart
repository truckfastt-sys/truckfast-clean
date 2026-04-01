import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:truckfastapp/utils/time_utils.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/utils/platform_utils.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:http/http.dart' as http;
import 'dart:io';
import 'package:path_provider/path_provider.dart';
// Note: typed data types (e.g., Uint8List) are re-exported by flutter/services.dart; no need to import dart:typed_data
import 'dart:convert';
import 'package:image/image.dart' as img;
import 'package:truckfastapp/config/branding.dart';
import 'package:truckfastapp/models/order.dart';
import 'package:truckfastapp/services/order_repository.dart';
import 'package:truckfastapp/components/skeleton_list.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/services/payment_repository.dart';
import 'package:truckfastapp/models/payment_method.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:truckfastapp/components/date_range_filter_bar.dart';
import 'package:truckfastapp/components/purchases_summary_bar.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;

class AdminOrdersPage extends StatefulWidget {
  const AdminOrdersPage({super.key, this.statusFilter, this.paymentStatusFilter, this.embedded = false});

  /// Optional shipping status filter. When provided, only orders with this
  /// shippingStatus will be shown. Example: 'entregue'.
  final String? statusFilter;

  /// Optional payment status filter.
  /// Supported values:
  /// - 'awaiting_payment': shows orders that are not finalized yet
  ///   (includes 'awaiting_*', 'pending', and specifically 'awaiting_whatsapp_link').
  final String? paymentStatusFilter;
  /// When true, builds only the page body without a Scaffold/AppBar,
  /// so it can be embedded inside tabs.
  final bool embedded;

  @override
  State<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class OrderOriginBadge extends StatelessWidget {
  const OrderOriginBadge({super.key, required this.order});
  final OrderInfo order;

  bool get _isAuction => (order.auctionId ?? '').trim().isNotEmpty;

  bool get _isPaymentLink {
    final type = (order.paymentType ?? '').trim().toLowerCase();
    final provider = (order.paymentProvider ?? '').trim().toLowerCase();
    final status = (order.paymentStatus ?? '').trim().toLowerCase();
    return type == 'whatsapp_link' || provider == 'whatsapp' || status == 'awaiting_whatsapp_link';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    late final String label;
    late final IconData icon;
    late final Color bg;
    late final Color fg;

    if (_isAuction) {
      label = 'Leilão';
      icon = Icons.gavel_outlined;
      bg = theme.colorScheme.tertiaryContainer;
      fg = theme.colorScheme.onTertiaryContainer;
    } else if (_isPaymentLink) {
      label = 'Link de pagamento';
      icon = Icons.link;
      bg = theme.colorScheme.secondaryContainer;
      fg = theme.colorScheme.onSecondaryContainer;
    } else {
      return const SizedBox.shrink();
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
          Text(label, style: theme.textTheme.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

class _AdminOrdersPageState extends State<AdminOrdersPage> {
  late final OrderRepository _repo;
    late final PaymentRepository _payRepo;
  DateTimeRange? _range;

  bool _isFinalizedPurchase(OrderInfo o) {
    final type = (o.paymentType ?? '').toLowerCase();
    final status = (o.paymentStatus ?? '').toLowerCase();

    // Auction flow creates an order immediately (awaiting_pix) even before payment.
    // We only consider it "finalized" once payment is confirmed.
    if (type == 'pix') {
      return status == 'confirmed' || status == 'paid' || status == 'approved' || status == 'completed';
    }

    // For card / PagBank / other online payments: only consider finalized after
    // explicit confirmation.
    return status == 'confirmed' || status == 'paid' || status == 'approved' || status == 'completed';
  }

  bool _isAwaitingPayment(OrderInfo o) {
    final status = (o.paymentStatus ?? '').trim().toLowerCase();
    if (status.isEmpty) return false;
    if (status == 'awaiting_whatsapp_link') return true;
    if (status.contains('await') || status.contains('pend')) return true;
    return false;
  }

  @override
  void initState() {
    super.initState();
    _repo = OrderRepository(FirebaseFirestore.instance);
      _payRepo = PaymentRepository(FirebaseFirestore.instance);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final df = DateFormat('dd/MM/yyyy HH:mm', 'pt_BR');
    final body = Column(children: [
      // Show date filter only for completed tab or when no specific status is set
      if ((widget.statusFilter == 'completed' || widget.statusFilter == null) && widget.paymentStatusFilter == null)
        DateRangeFilterBar(range: _range, onPick: _pickRange, onClear: () => setState(() => _range = null)),
      Expanded(
        child: StreamBuilder<List<OrderInfo>>(
          // In completed mode, we list all finalized purchases (created orders), independent of shipping status.
          stream: _repo.streamAll(limit: 500),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const CustomScrollView(slivers: [SkeletonList(itemCount: 6, itemHeight: 96)]);
            }
            List<OrderInfo> items = snap.data!;

            // Payment status filter
            if (widget.paymentStatusFilter == 'awaiting_payment') {
              items = items.where(_isAwaitingPayment).toList(growable: false);
              // For awaiting payments, show newest first (createdAt)
              items = List<OrderInfo>.from(items)..sort((a, b) => b.createdAt.compareTo(a.createdAt));
            }

            // In the "Compras finalizadas" tab, show only purchases that are effectively paid/confirmed.
            if (widget.statusFilter == 'completed') {
              items = items.where(_isFinalizedPurchase).toList(growable: false);
            }

            // Only apply shippingStatus filter when explicitly filtering by a status like 'entregue'.
            if (widget.statusFilter != null && widget.statusFilter != 'completed') {
              items = items.where((o) => (o.shippingStatus ?? '') == widget.statusFilter).toList(growable: false);
            }
            if ((widget.statusFilter == 'completed' || widget.statusFilter == null) && widget.paymentStatusFilter == null) {
              items = _applyDateFilter(items, _range);
              // Sort by order sequence (DDMMYYYY-#####), newest sequence first. Fallback to createdAt.
              items = List<OrderInfo>.from(items)
                ..sort((a, b) => _compareBySequenceDesc(a, b));
            }
            if (items.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: EmptyState(
                    icon: Icons.inbox_outlined,
                    title: (widget.paymentStatusFilter == 'awaiting_payment')
                        ? 'Nenhum pedido aguardando pagamento'
                        : (widget.statusFilter == 'entregue' || widget.statusFilter == 'completed')
                            ? 'Nenhuma compra finalizada'
                            : 'Nenhuma submissão encontrada',
                    message: (widget.paymentStatusFilter == 'awaiting_payment')
                        ? 'Assim que um cliente solicitar link via WhatsApp, ele aparecerá aqui para aprovação manual.'
                        : (widget.statusFilter == 'entregue' || widget.statusFilter == 'completed')
                        ? 'Ajuste o filtro de datas ou aguarde novas compras.'
                        : 'Os pedidos dos clientes aparecerão aqui assim que forem enviados.',
                    primaryAction: EmptyStateAction(label: 'Voltar ao início', onPressed: () => context.go('/'), icon: Icons.home),
                    secondaryAction: EmptyStateAction(label: 'Abrir marketplace', onPressed: () => context.push('/marketplace'), icon: Icons.storefront),
                  ),
                ),
              );
            }

            // Totals for completed tab
            final showSummary = (widget.statusFilter == 'completed' || widget.statusFilter == null) && widget.paymentStatusFilter == null;
            final totalOrders = items.length;
            final totalValue = items.fold<double>(0, (sum, e) => sum + e.total);

            return Column(children: [
              if (showSummary)
                Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 8), child: PurchasesSummaryBar(totalOrders: totalOrders, totalValue: totalValue)),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  itemBuilder: (context, index) {
                    final o = items[index];
                    return Card(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      child: ListTile(
                        title: Text(o.nomeRazao, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if ((o.orderNumber ?? '').isNotEmpty) Text('Nº ${o.orderNumber}', style: theme.textTheme.bodySmall),
                          if (widget.paymentStatusFilter == 'awaiting_payment') ...[
                            const SizedBox(height: 6),
                            OrderOriginBadge(order: o),
                          ],
                          Text('${o.orderTitle} • Qtd ${o.quantity} • Total R\$ ${o.total.toStringAsFixed(2)}'),
                          const SizedBox(height: 4),
                          Text('${df.format(TimeUtils.toSaoPaulo(o.createdAt))} • ${o.userEmail}'),
                        ]),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          if ((widget.statusFilter == 'completed' || widget.statusFilter == null) && widget.paymentStatusFilter == null)
                            IconButton(
                              icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                              tooltip: 'Excluir',
                              onPressed: () => _confirmDelete(context, o),
                            ),
                          Icon(Icons.chevron_right, color: theme.colorScheme.primary),
                        ]),
                        onTap: () => _showDetails(context, o),
                      ),
                    );
                  },
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemCount: items.length,
                ),
              ),
            ]);
          },
        ),
      ),
    ]);

    if (widget.embedded) return body;
    return Scaffold(
      appBar: BackAppBar(
        title: Text(
          (widget.paymentStatusFilter == 'awaiting_payment')
              ? 'Pedidos aguardando pagamento'
              : (widget.statusFilter == 'entregue' || widget.statusFilter == 'completed')
                  ? 'Compras finalizadas'
                  : 'Pedidos / Dados NF & Envio',
        ),
      ),
      body: body,
    );
  }

  // Opens a material date range picker and stores the selection
  void _pickRange() async {
    try {
      final now = DateTime.now();
      final initialStart = _range?.start ?? now.subtract(const Duration(days: 30));
      final initialEnd = _range?.end ?? now;
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 5, 1, 1),
        lastDate: DateTime(now.year + 5, 12, 31),
        initialDateRange: DateTimeRange(start: initialStart, end: initialEnd),
        saveText: 'Aplicar',
      );
      if (picked != null && mounted) {
        // Normalize to full-day inclusive range
        final start = DateTime(picked.start.year, picked.start.month, picked.start.day);
        final end = DateTime(picked.end.year, picked.end.month, picked.end.day, 23, 59, 59, 999);
        setState(() => _range = DateTimeRange(start: start, end: end));
      }
    } catch (e) {
      debugPrint('AdminOrders: date range pick failed: $e');
    }
  }

  // Filters orders by the provided inclusive date range on createdAt
  List<OrderInfo> _applyDateFilter(List<OrderInfo> items, DateTimeRange? range) {
    if (range == null) return items;
    final start = range.start;
    final end = range.end;
    return items.where((o) {
      final t = o.createdAt;
      return (t.isAfter(start) || _isSameMoment(t, start)) && (t.isBefore(end) || _isSameMoment(t, end));
    }).toList(growable: false);
  }

  bool _isSameMoment(DateTime a, DateTime b) => a.millisecondsSinceEpoch == b.millisecondsSinceEpoch;

  // Compares two orders by their orderNumber sequence in descending order.
  // Expected format: DDMMYYYY-00001. If missing or malformed, falls back to createdAt.
  int _compareBySequenceDesc(OrderInfo a, OrderInfo b) {
    final ak = _keyFromOrderNumber(a.orderNumber, a.createdAt);
    final bk = _keyFromOrderNumber(b.orderNumber, b.createdAt);
    // Descending: compare bk vs ak
    if (bk > ak) return 1;
    if (bk < ak) return -1;
    return 0;
  }

  // Builds a comparable integer key from orderNumber.
  // Key layout: YYYYMMDD * 1,000,000 + sequence (ensures date precedence, then sequence).
  int _keyFromOrderNumber(String? orderNumber, DateTime createdAt) {
    try {
      final on = (orderNumber ?? '').trim();
      if (on.isEmpty) return _keyFromDate(createdAt);
      final parts = on.split('-');
      if (parts.length != 2) return _keyFromDate(createdAt);
      final ddmmyyyy = parts[0];
      final seqStr = parts[1];
      if (ddmmyyyy.length != 8) return _keyFromDate(createdAt);
      final dd = int.parse(ddmmyyyy.substring(0, 2));
      final mm = int.parse(ddmmyyyy.substring(2, 4));
      final yyyy = int.parse(ddmmyyyy.substring(4, 8));
      final yyyymmdd = (yyyy * 10000) + (mm * 100) + dd;
      final seq = int.tryParse(seqStr) ?? 0;
      return (yyyymmdd * 1000000) + seq;
    } catch (e) {
      debugPrint('AdminOrders: parse orderNumber failed: $e');
      return _keyFromDate(createdAt);
    }
  }

  int _keyFromDate(DateTime d) {
    final yyyymmdd = (d.year * 10000) + (d.month * 100) + d.day;
    // Use seconds since start of day to keep relative order within the day
    final seconds = d.hour * 3600 + d.minute * 60 + d.second;
    return (yyyymmdd * 1000000) + seconds; // reuse same magnitude as sequence key
  }

  // Quick delete from list with confirmation dialog
  Future<void> _confirmDelete(BuildContext context, OrderInfo o) async {
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(context: context, builder: (dCtx) {
      return AlertDialog(
        title: const Text('Excluir pedido?'),
        content: const Text('Esta ação é permanente e removerá este pedido do histórico do cliente.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dCtx).pop(false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            child: const Text('Excluir'),
          ),
        ],
      );
    });
    if (confirmed != true) return;
    try {
      await _repo.delete(o.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pedido excluído')));
    } catch (e) {
      debugPrint('AdminOrders: quick delete failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao excluir pedido')));
    }
  }

  void _showDetails(BuildContext context, OrderInfo o) {
    final rootContext = context; // preserve page context for SnackBars/navigation
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => AdminOrderDetailsSheet(
        order: o,
        repo: _repo,
        payRepo: _payRepo,
        onDeleted: () {
          if (mounted) {
            Navigator.of(ctx).pop();
            ScaffoldMessenger.of(rootContext).showSnackBar(const SnackBar(content: Text('Pedido excluído')));
          }
        },
      ),
    );
  }

}

/// Bottom sheet extraído para manter estado e controladores entre rebuilds do modal.
class AdminOrderDetailsSheet extends StatefulWidget {
  const AdminOrderDetailsSheet({super.key, required this.order, required this.repo, required this.payRepo, this.onDeleted});
  final OrderInfo order;
  final OrderRepository repo;
  final PaymentRepository payRepo;
  final VoidCallback? onDeleted;

  @override
  State<AdminOrderDetailsSheet> createState() => _AdminOrderDetailsSheetState();
}

class _AdminOrderDetailsSheetState extends State<AdminOrderDetailsSheet> {
  late final TextEditingController trackingCtrl;
  late final TextEditingController costCtrl;
  late String localStatus;
  String? localPaymentType;
  String? localPaymentRef;
  double? localShippingCost;
  bool localShippingPaid = false;
  bool saving = false;
  bool generating = false;
  final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  Map<String, String> get statusOptions => const {
        'aguardando_envio': 'Aguardando envio',
        'enviado': 'Enviado',
      };

  @override
  void initState() {
    super.initState();
    final o = widget.order;
    trackingCtrl = TextEditingController(text: o.trackingCode ?? '');
    costCtrl = TextEditingController(text: o.shippingCost == null ? '' : o.shippingCost!.toStringAsFixed(2));
    localStatus = o.shippingStatus ?? 'aguardando_envio';
    localPaymentType = o.shippingPaymentType;
    localPaymentRef = o.shippingPaymentRef;
    localShippingCost = o.shippingCost;
    localShippingPaid = o.shippingPaid;
  }

  @override
  void dispose() {
    trackingCtrl.dispose();
    costCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final o = widget.order;
    try {
      setState(() => saving = true);
      double? cost;
      if (costCtrl.text.trim().isNotEmpty) {
        cost = double.tryParse(costCtrl.text.trim().replaceAll(',', '.'));
      }
      final tracking = trackingCtrl.text.trim();
      debugPrint('AdminOrdersSheet: save id=${o.id} status=$localStatus tracking=$tracking cost=$cost');
      await widget.repo.updateWithAdminFallback(o.id, {
        'shippingStatus': localStatus,
        'trackingCode': tracking,
        'shippingCost': cost,
      });
      if (mounted) {
        setState(() {
          if (cost != null) localShippingCost = cost;
        });
      }
      // Auto-generate charge if cost>0 and none exists
      final alreadyHasCharge = ((o.shippingPaymentType ?? '').isNotEmpty) && ((o.shippingPaymentRef ?? '').isNotEmpty);
      final hasCost = (localShippingCost ?? 0) > 0;
      if (hasCost && !alreadyHasCharge) {
        await _createOrUpdateCharge();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Envio atualizado')));
    } catch (e) {
      debugPrint('AdminOrdersSheet: save failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao salvar envio')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _createOrUpdateCharge() async {
    final o = widget.order;
    // Shipping charges: only via PagBank (no manual Pix key flow).
    final methods = await widget.payRepo.streamMethods().first;
    PaymentMethod? pagBank;
    for (final m in methods) {
      if (m.provider == 'pagbank' && (m.providerRef != null && m.providerRef!.isNotEmpty)) pagBank = m;
    }
    final bankRef = pagBank?.providerRef;
    final paymentType = 'pagbank';
    final paymentRef = (bankRef ?? '').trim();
    if (paymentRef.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nenhuma referência PagBank configurada para cobrança de frete.')));
      }
      return;
    }
    await widget.repo.updateWithAdminFallback(o.id, {
      'shippingPaymentType': paymentType,
      'shippingPaymentRef': paymentRef,
      'shippingPaid': false,
      'shippingChargeCreatedAt': FieldValue.serverTimestamp(),
    });
    if (mounted) {
      setState(() {
        localPaymentType = paymentType;
        localPaymentRef = paymentRef;
        localShippingPaid = false;
      });
    }
    // Notify user
    try {
      final statusLabel = statusOptions[localStatus] ?? localStatus;
      final details = <String>[];
      if ((localShippingCost ?? 0) > 0) details.add('Valor do frete: ' + currency.format(localShippingCost));
      final tracking = trackingCtrl.text.trim();
      if (tracking.isNotEmpty) details.add('Rastreio: ' + tracking.toUpperCase());
      if (statusLabel.isNotEmpty) details.add('Status: ' + statusLabel);
      final payLabel = paymentType == 'pix' ? 'Pix' : 'PagBank';
      details.add('Pagamento: ' + payLabel + ' • ' + paymentRef);
      final body = details.join(' • ');
      await FirebaseFirestore.instance.collection(FirestorePaths.notifications).add({
        'type': 'order',
        'kind': 'shipping_charge',
        'audience': 'user',
        'userId': o.userId,
        'title': 'Cobrança de frete do pedido ' + ((o.orderNumber ?? '').isNotEmpty ? (o.orderNumber as String) : ''),
        'body': body,
        if ((o.imageUrl ?? '').isNotEmpty) 'imageUrl': o.imageUrl,
        'orderId': o.id,
        'orderNumber': o.orderNumber,
        'route': '/purchase-history?show=' + Uri.encodeComponent(o.id),
        'createdAt': Timestamp.now(),
      });
    } catch (e) {
      debugPrint('AdminOrdersSheet: notification failed: $e');
    }
  }

  Future<void> _generateFreightCharge() async {
    try {
      setState(() => generating = true);
      final tracking = trackingCtrl.text.trim();
      double? cost;
      if (costCtrl.text.trim().isNotEmpty) {
        cost = double.tryParse(costCtrl.text.trim().replaceAll(',', '.'));
      }
      if (tracking.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe o código de rastreio.')));
        return;
      }
      if (cost == null || cost <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe o valor do frete.')));
        return;
      }
      // Persist all fields in one go
      final o = widget.order;
      final methods = await widget.payRepo.streamMethods().first;
      PaymentMethod? pagBank;
      for (final m in methods) {
        if ((m.provider == 'pagbank') && (m.providerRef != null && m.providerRef!.isNotEmpty)) pagBank = m;
      }
      final bankRef = pagBank?.providerRef;
      final paymentType = 'pagbank';
      final paymentRef = (bankRef ?? '').trim();
      if (paymentRef.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nenhuma referência PagBank configurada para cobrança de frete.')));
        return;
      }
      await widget.repo.updateWithAdminFallback(o.id, {
        'shippingStatus': localStatus,
        'trackingCode': tracking,
        'shippingCost': cost,
        'shippingPaymentType': paymentType,
        'shippingPaymentRef': paymentRef,
        'shippingPaid': false,
        'shippingChargeCreatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        setState(() {
          localShippingCost = cost;
          localPaymentType = paymentType;
          localPaymentRef = paymentRef;
          localShippingPaid = false;
        });
      }
      // Notify
      try {
        final statusLabel = statusOptions[localStatus] ?? localStatus;
        final parts = <String>[
          'Valor do frete: ' + currency.format(cost),
          'Rastreio: ' + tracking.toUpperCase(),
          if (statusLabel.isNotEmpty) 'Status: ' + statusLabel,
          'Pagamento: ' + (paymentType == 'pix' ? 'Pix' : 'PagBank') + ' • ' + paymentRef,
        ];
        final body = parts.join(' • ');
        await FirebaseFirestore.instance.collection(FirestorePaths.notifications).add({
          'type': 'order',
          'kind': 'shipping_charge',
          'audience': 'user',
          'userId': o.userId,
          'title': 'Cobrança de frete do pedido ' + ((o.orderNumber ?? '').isNotEmpty ? (o.orderNumber as String) : ''),
          'body': body,
          if ((o.imageUrl ?? '').isNotEmpty) 'imageUrl': o.imageUrl,
          'orderId': o.id,
          'orderNumber': o.orderNumber,
          'route': '/purchase-history?show=' + Uri.encodeComponent(o.id),
          'createdAt': Timestamp.now(),
        });
      } catch (e) {
        debugPrint('AdminOrdersSheet: freight charge notification failed: $e');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Cobrança de frete criada (${currency.format(cost)})')));
      }
    } catch (e) {
      debugPrint('AdminOrdersSheet: generate charge failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao gerar cobrança')));
      }
    } finally {
      if (mounted) setState(() => generating = false);
    }
  }

  Future<void> _confirmAndDelete() async {
    final theme = Theme.of(context);
    final o = widget.order;
    final confirmed = await showDialog<bool>(context: context, builder: (dCtx) {
      return AlertDialog(
        title: const Text('Excluir pedido?'),
        content: const Text('Esta ação é permanente e removerá este pedido do histórico do cliente.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dCtx).pop(false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            child: const Text('Excluir'),
          ),
        ],
      );
    });
    if (confirmed != true) return;
    try {
      await widget.repo.delete(o.id);
      widget.onDeleted?.call();
    } catch (e) {
      debugPrint('AdminOrdersSheet: delete failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao excluir pedido')));
      }
    }
  }

  bool get _canApproveWhatsAppPayment {
    final o = widget.order;
    final type = (o.paymentType ?? '').trim().toLowerCase();
    final provider = (o.paymentProvider ?? '').trim().toLowerCase();
    final status = (o.paymentStatus ?? '').trim().toLowerCase();
    final isWhatsApp = type == 'whatsapp_link' || provider == 'whatsapp';
    final isAwaiting = status == 'awaiting_whatsapp_link' || status.contains('await') || status.contains('pend');
    final isFinal = status == 'confirmed' || status == 'paid' || status == 'approved' || status == 'completed';
    return isWhatsApp && isAwaiting && !isFinal;
  }

  Future<void> _approveWhatsAppPayment() async {
    final o = widget.order;
    try {
      setState(() => saving = true);
      final approver = fb_auth.FirebaseAuth.instance.currentUser?.email ?? 'admin';
      await widget.repo.updateWithAdminFallback(o.id, {
        'paymentStatus': 'approved',
        'paymentApprovedBy': approver,
        'paymentApprovedAt': FieldValue.serverTimestamp(),
      });

      // Upgrade buyer notification from “Pedido recebido” to “Pedido finalizado”.
      // Do it here because the admin is approving the payment, so the buyer's
      // device may not be online at that moment.
      try {
        final snap = await FirebaseFirestore.instance
            .collection(FirestorePaths.notifications)
            .where('orderId', isEqualTo: o.id)
            .limit(25)
            .get();
        if (snap.docs.isNotEmpty) {
          final titleText = 'Pedido finalizado ✅';
          final number = (o.orderNumber ?? '').trim();
          final bodyText = [
            if (number.isNotEmpty) 'Pagamento confirmado. Pedido $number finalizado.',
            if (o.orderTitle.trim().isNotEmpty) o.orderTitle.trim(),
          ].join(' ');
          final batch = FirebaseFirestore.instance.batch();
          var touched = 0;
          for (final d in snap.docs) {
            final data = d.data();
            if ((data['audience'] as String?) != 'user') continue;
            if ((data['userId'] as String?) != o.userId) continue;
            final kind = (data['kind'] as String?) ?? '';
            final currentTitle = (data['title'] as String?) ?? '';
            final looksLikeReceived = currentTitle.toLowerCase().contains('pedido recebido') || (data['body'] as String?)?.toLowerCase().contains('aguardando confirma') == true;
            if (!(kind == 'order_created' || kind.isEmpty) || !looksLikeReceived) continue;
            batch.update(d.reference, {
              'title': titleText,
              'body': bodyText,
              'status': 'finalized',
              'updatedAt': FieldValue.serverTimestamp(),
            });
            touched += 1;
          }
          if (touched > 0) await batch.commit();
        }
      } catch (e) {
        debugPrint('AdminOrdersSheet: upgrade buyer notification failed: $e');
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pagamento aprovado.')));
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('AdminOrdersSheet: approve WhatsApp payment failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao aprovar pagamento.')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final o = widget.order;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Detalhes', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          _rowLocal('Cliente', o.nomeRazao),
          _rowLocal('CPF/CNPJ', o.cpfCnpj),
          if (o.inscricaoEstadual != null && o.inscricaoEstadual!.isNotEmpty) _rowLocal('IE', o.inscricaoEstadual!),
          _rowLocal('WhatsApp', o.telefone),
          const Divider(height: 24),
          _rowLocal('Endereço', '${o.endereco}, ${o.numero}${o.complemento != null ? ' - ${o.complemento}' : ''}'),
          _rowLocal('Bairro', o.bairro),
          _rowLocal('Cidade/UF', '${o.cidade} / ${o.estado}'),
          _rowLocal('CEP', o.cep),
          const Divider(height: 24),
          _rowLocal('Pedido', o.orderTitle),
          if ((o.orderNumber ?? '').isNotEmpty) _rowLocal('Número do pedido', o.orderNumber!),
          _rowLocal('Qtd', o.quantity.toString()),
          _rowLocal('Total', 'R\$ ${o.total.toStringAsFixed(2)}'),
          if ((o.paymentType ?? '').isNotEmpty) _rowLocal('Pagamento', (o.paymentLabel ?? o.paymentType ?? '').toString()),
          if ((o.paymentStatus ?? '').isNotEmpty) _rowLocal('Status pagamento', (o.paymentStatus ?? '').toString()),
          if (_canApproveWhatsAppPayment) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: saving ? null : _approveWhatsAppPayment,
                icon: Icon(Icons.verified_outlined, color: Theme.of(context).colorScheme.onPrimary),
                label: Text('Aprovar pagamento (WhatsApp)', style: TextStyle(color: Theme.of(context).colorScheme.onPrimary)),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text('Envio', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(width: 140, child: Text('Status', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: statusOptions.keys.contains(localStatus) ? localStatus : 'aguardando_envio',
                items: statusOptions.entries
                    .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(growable: false),
                onChanged: (v) => setState(() => localStatus = v ?? 'aguardando_envio'),
                decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(width: 140, child: Text('Rastreio', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: trackingCtrl,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-]'))],
                decoration: const InputDecoration(hintText: 'LB123456789BR', border: OutlineInputBorder(), isDense: true),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(width: 140, child: Text('Frete (R\$)', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: costCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: const InputDecoration(hintText: '0,00', border: OutlineInputBorder(), isDense: true),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: saving ? null : _save,
                icon: saving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: const Text('Salvar envio'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: generating ? null : _generateFreightCharge,
                icon: generating
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.request_quote),
                label: const Text('Gerar cobrança de frete'),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          if (((localPaymentType ?? widget.order.shippingPaymentType) ?? '').isNotEmpty)
            Text('Cobrança atual: ${((localPaymentType ?? widget.order.shippingPaymentType) == 'pix') ? 'Pix' : 'PagBank'} • ${((localPaymentRef ?? widget.order.shippingPaymentRef) ?? '').toString()}'),
          if ((localShippingCost ?? widget.order.shippingCost) != null)
            Text('Valor do frete: ' + currency.format((localShippingCost ?? widget.order.shippingCost)!)),
          const SizedBox(height: 8),
          if (localShippingPaid || widget.order.shippingPaid)
            Row(children: [
              const Icon(Icons.verified, color: Colors.green),
              const SizedBox(width: 6),
              Text('Frete marcado como pago', style: theme.textTheme.bodyMedium?.copyWith(color: Colors.green)),
            ]),
          const SizedBox(height: 16),
          // Share via WhatsApp (order and image)
          FilledButton.icon(
            onPressed: () async {
              // Close the sheet first so the admin can return to the list without getting stuck.
              context.pop();
              await Future<void>.delayed(const Duration(milliseconds: 150));
              await _sendOrderViaWhatsApp(o);
            },
            icon: const Icon(Icons.chat_outlined),
            label: const Text('Enviar via WhatsApp'),
          ),
          const SizedBox(height: 8),
          if (isWeb)
            Text(
              'No navegador, o WhatsApp envia apenas o texto. O anexo de imagem só funciona nos apps Android/iOS.',
              style: theme.textTheme.bodySmall,
            ),
          if (isWeb) const SizedBox(height: 8),
          const Divider(height: 24),
          Text('Ações', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _confirmAndDelete,
            icon: Icon(Icons.delete_forever, color: theme.colorScheme.error),
            label: Text('Excluir pedido', style: TextStyle(color: theme.colorScheme.error)),
            style: OutlinedButton.styleFrom(side: BorderSide(color: theme.colorScheme.error)),
          ),
        ]),
      ),
    );
  }

  Widget _rowLocal(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 140, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
          const SizedBox(width: 8),
          Expanded(child: Text(v, softWrap: true)),
        ]),
      );

  // WhatsApp share helpers (reused pattern from PurchaseHistoryPage)
  Future<void> _sendOrderViaWhatsApp(OrderInfo o) async {
    final message = _buildWhatsAppMessage(o);
    // Prefer product image; if empty, share text-only.
    final imgUrl = (o.imageUrl ?? '').trim();
    debugPrint('Admin WA share: chosen imgUrl len=${imgUrl.length}');

    if (isMobile && imgUrl.isNotEmpty) {
      try {
        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Preparando imagem para compartilhar…')));
        }
        final path = await _downloadImageToTempFile(imgUrl);
        if (path != null) {
          final mime = _mimeFromPath(path);
          // ignore: deprecated_member_use, deprecated_member_use_from_same_package
          await Share.shareXFiles([XFile(path, mimeType: mime)], text: message);
          if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
          return;
        }
      } catch (e) {
        debugPrint('Admin WA share: image attach failed: $e');
      } finally {
        if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }
    }

    // Fallback (Web or no image): open WhatsApp with text-only
    try {
      final phone = Branding.supportWhatsAppPhone.trim();
      final base = phone.isEmpty ? 'https://wa.me/' : 'https://wa.me/' + phone;
      final msgWithLink = imgUrl.isNotEmpty ? (message + '\n' + imgUrl) : message;
      final uri = Uri.parse(base).replace(queryParameters: {'text': msgWithLink});
      debugPrint('Admin WA share (text-only): ' + uri.toString());
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')));
      }
    } catch (e) {
      debugPrint('Admin WA launch failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao abrir o WhatsApp.')));
      }
    }
  }

  // Downloads image into a temporary file to ensure WhatsApp receives a real file URI
  Future<String?> _downloadImageToTempFile(String url) async {
    try {
      // Load bytes from network, asset, or data URL
      final resolved = await _loadImageBytesWithMime(url);
      if (resolved == null) return null;
      final originalBytes = resolved.bytes;
      final contentType = resolved.contentType;
      String baseName = resolved.baseName.isNotEmpty ? resolved.baseName : 'pedido_${widget.order.id}';

      // Re-encode to JPEG for maximum WhatsApp compatibility
      Uint8List bytesToWrite = originalBytes;
      String ext = 'jpg';
      try {
        final decodedImage = img.decodeImage(originalBytes);
        if (decodedImage != null) {
          final jpg = img.encodeJpg(decodedImage, quality: 90);
          bytesToWrite = Uint8List.fromList(jpg);
          ext = 'jpg';
        } else {
          // If cannot decode, use original bytes and derive extension from content-type
          ext = _extFromContentType(contentType);
        }
      } catch (e) {
        debugPrint('Admin WA share: re-encode JPEG failed: $e');
        ext = _extFromContentType(contentType);
        bytesToWrite = originalBytes;
      }

      final tmpDir = await getTemporaryDirectory();
      final filePath = '${tmpDir.path}/$baseName.$ext';
      final f = File(filePath);
      await f.writeAsBytes(bytesToWrite, flush: true);
      return f.path;
    } catch (e) {
      debugPrint('Admin WA share: saving temp image failed: $e');
      return null;
    }
  }

  // Helper to support http(s), assets/, and data: URLs
  // Returns bytes, contentType (e.g., image/jpeg), and a suggested baseName without extension
  Future<_ResolvedImage?> _loadImageBytesWithMime(String url) async {
    try {
      if (url.startsWith('data:')) {
        final comma = url.indexOf(',');
        if (comma == -1) return null;
        final header = url.substring(5, comma); // e.g. image/png;base64
        final dataPart = url.substring(comma + 1);
        final isBase64 = header.contains(';base64');
        final mime = header.split(';').first.toLowerCase();
        final bytes = isBase64 ? Uint8List.fromList(base64Decode(dataPart)) : Uint8List.fromList(utf8.encode(dataPart));
        return _ResolvedImage(bytes: bytes, contentType: mime, baseName: 'pedido_${widget.order.id}');
      }
      if (url.startsWith('assets/')) {
        final data = await rootBundle.load(url);
        final base = url.split('/').last.split('.').first;
        final mime = _mimeFromPath(url);
        return _ResolvedImage(bytes: data.buffer.asUint8List(), contentType: mime, baseName: base);
      }
      if (url.startsWith('http://') || url.startsWith('https://')) {
        final resp = await http.get(Uri.parse(url));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          debugPrint('Admin WA share: image download failed ${resp.statusCode}');
          return null;
        }
        final parsed = Uri.parse(url);
        String baseName = 'pedido_${widget.order.id}';
        if (parsed.pathSegments.isNotEmpty) {
          final last = parsed.pathSegments.last;
          final decoded = Uri.decodeComponent(last);
          baseName = decoded.split('/').last.split('.').first;
          if (baseName.isEmpty) baseName = 'pedido_${widget.order.id}';
        }
        final ct = (resp.headers['content-type'] ?? '').split(';').first.trim().toLowerCase();
        final contentType = ct.isEmpty ? _mimeFromPath(url) : ct;
        return _ResolvedImage(bytes: resp.bodyBytes, contentType: contentType, baseName: baseName);
      }
      // Unsupported scheme
      debugPrint('Admin WA share: unsupported image URL "$url"');
      return null;
    } catch (e) {
      debugPrint('Admin WA share: load image failed: $e');
      return null;
    }
  }


  String _extFromContentType(String ct) {
    switch (ct) {
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/jpeg':
      case 'image/jpg':
        return 'jpg';
      default:
        return 'jpg';
    }
  }

  String _mimeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    return 'image/jpeg';
  }

  String _buildWhatsAppMessage(OrderInfo o) {
    final df = DateFormat('dd/MM/yyyy HH:mm', 'pt_BR');
    final b = StringBuffer();
    b.writeln('Olá! Seguem os detalhes do seu pedido.');
    if ((o.orderNumber ?? '').isNotEmpty) b.writeln('Pedido: ' + (o.orderNumber ?? ''));
    b.writeln('Produto: ' + o.orderTitle);
    b.writeln('Quantidade: ' + o.quantity.toString());
    b.writeln('Total: R\$ ' + o.total.toStringAsFixed(2));
    if ((o.paymentLabel ?? '').isNotEmpty) b.writeln('Pagamento: ' + (o.paymentLabel ?? ''));
    b.writeln('—');
    b.writeln('Dados fiscais:');
    b.writeln('Nome/Razão: ' + o.nomeRazao);
    b.writeln('CPF/CNPJ: ' + o.cpfCnpj);
    if ((o.inscricaoEstadual ?? '').isNotEmpty) b.writeln('IE: ' + (o.inscricaoEstadual ?? ''));
    if ((o.telefone).isNotEmpty) b.writeln('Telefone: ' + (o.telefone));
    b.writeln('—');
    b.writeln('Endereço de entrega:');
    final comp = (o.complemento ?? '').isEmpty ? '' : (' - ' + o.complemento!);
    b.writeln(o.endereco + ', ' + o.numero + comp);
    b.writeln(o.bairro + ' • ' + o.cidade + '/' + o.estado + ' • CEP ' + o.cep);
    if ((o.trackingCode ?? '').isNotEmpty) b.writeln('Rastreio: ' + (o.trackingCode ?? ''));
    b.writeln('Criado em: ' + df.format(TimeUtils.toSaoPaulo(o.createdAt)));
    return b.toString();
  }
}

class _ResolvedImage {
  final Uint8List bytes;
  final String contentType;
  final String baseName;
  const _ResolvedImage({required this.bytes, required this.contentType, required this.baseName});
}
