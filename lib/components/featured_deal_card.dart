import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/components/app_image.dart';

/// Large highlight card for the Home "Promoção do dia" section
class FeaturedDealCard extends StatelessWidget {
  final Part part;
  final VoidCallback onTap;
  const FeaturedDealCard({super.key, required this.part, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: Container(
        height: 180,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          gradient: AppGradients.hero,
          border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.1)),
        ),
        child: Row(children: [
          // Image
          Expanded(
            flex: 4,
            child: ClipRRect(
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(AppRadius.xl)),
              child: Stack(fit: StackFit.expand, children: [
                AppImage(imageUrl: part.imageUrl, fit: BoxFit.cover),
                Positioned(
                  top: 12,
                  left: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(children: [
                        Icon(Icons.local_fire_department_outlined, color: Theme.of(context).colorScheme.primary, size: 18),
                        const SizedBox(width: 6),
                        Text('Promoção do dia', style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          // Info
          Expanded(
            flex: 6,
            child: Padding(
              // Keep vertical padding compact to avoid small-screen overflows
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(part.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Icon(Icons.inventory_2_outlined, size: 16, color: Theme.of(context).colorScheme.secondary),
                    const SizedBox(width: 6),
                    Text(part.conditionLabel, style: Theme.of(context).textTheme.labelSmall),
                  ]),
                  const SizedBox(height: 6),
                  Text(
                    currency.format(part.price),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: ElevatedButton.icon(
                        onPressed: onTap,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: Icon(Icons.local_offer, color: Theme.of(context).colorScheme.onPrimary),
                        label: const Text('Ver oferta'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
