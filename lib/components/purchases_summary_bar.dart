import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Compact summary for a list of purchases, showing count and total amount.
class PurchasesSummaryBar extends StatelessWidget {
  const PurchasesSummaryBar({super.key, required this.totalOrders, required this.totalValue});

  final int totalOrders;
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
              child: Icon(Icons.receipt_long, color: cs.primary, size: 18),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Compras', style: labelStyle),
              Text('$totalOrders', style: valueStyle),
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
              Text('Valor total', style: labelStyle),
              Text(currency.format(totalValue), style: valueStyle),
            ]),
          ]),
        ),
      ]),
    );
  }
}
