import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// A reusable date range filter bar with a calendar button and optional clear action.
///
/// Displays a single OutlinedButton with the current range label and an optional
/// trailing clear icon button when a range is selected.
class DateRangeFilterBar extends StatelessWidget {
  const DateRangeFilterBar({super.key, required this.range, required this.onPick, this.onClear});

  final DateTimeRange? range;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final df = DateFormat('dd/MM/yyyy');
    final label = range == null ? 'Filtrar por data' : '${df.format(range!.start)} - ${df.format(range!.end)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onPick,
            icon: const Icon(Icons.calendar_today),
            label: Text(label, overflow: TextOverflow.ellipsis),
          ),
        ),
        const SizedBox(width: 8),
        if (range != null && onClear != null)
          IconButton(
            onPressed: onClear,
            tooltip: 'Limpar filtro',
            icon: Icon(Icons.filter_alt_off, color: cs.primary),
          ),
      ]),
    );
  }
}
