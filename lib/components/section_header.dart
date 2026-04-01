import 'package:flutter/material.dart';
import 'package:truckfastapp/theme.dart';

class SectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onSeeAll;

  const SectionHeader({
    super.key,
    required this.title,
    this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 24,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const <Color>[BrandColors.yellow, BrandColors.graphite],
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
          if (onSeeAll != null)
            TextButton(
              onPressed: onSeeAll,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                foregroundColor: cs.secondary,
              ),
              child: Row(children: [
                Text('Ver todos', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: cs.secondary)),
                const SizedBox(width: 6),
                Icon(Icons.arrow_forward_rounded, size: 18, color: cs.secondary),
              ]),
            ),
        ],
      ),
    );
  }
}
