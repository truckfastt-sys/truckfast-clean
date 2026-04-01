import 'package:flutter/material.dart';
import 'package:truckfastapp/components/shimmer.dart';
import 'package:truckfastapp/theme.dart';

/// SkeletonGrid renders a grid of shimmering placeholders that mimics card content.
/// Use for loading states before real data is available.
class SkeletonGrid extends StatelessWidget {
  final int itemCount;
  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final double childAspectRatio;

  const SkeletonGrid({
    super.key,
    this.itemCount = 6,
    this.crossAxisCount = 2,
    this.mainAxisSpacing = 16,
    this.crossAxisSpacing = 16,
    this.childAspectRatio = 0.62,
  });

  @override
  Widget build(BuildContext context) {
    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: mainAxisSpacing,
        crossAxisSpacing: crossAxisSpacing,
        childAspectRatio: childAspectRatio,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) => _SkeletonCard(),
        childCount: itemCount,
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.lg);
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Image placeholder
          Expanded(
            child: Shimmer(borderRadius: BorderRadius.only(
              topLeft: Radius.circular(AppRadius.lg),
              topRight: Radius.circular(AppRadius.lg),
            )),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                // Title line
                SizedBox(height: 12, child: Shimmer(borderRadius: BorderRadius.all(Radius.circular(6)))),
                SizedBox(height: 8),
                // Price line (shorter)
                SizedBox(height: 12, child: Shimmer(borderRadius: BorderRadius.all(Radius.circular(6)))),
                SizedBox(height: 8),
                // Meta line
                SizedBox(height: 12, child: Shimmer(borderRadius: BorderRadius.all(Radius.circular(6)))),
              ],
            ),
          )
        ],
      ),
    );
  }
}
