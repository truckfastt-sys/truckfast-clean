import 'package:flutter/material.dart';
import 'package:truckfastapp/theme.dart';
import 'package:truckfastapp/components/shimmer.dart';

/// SkeletonList renders a vertical list of shimmering placeholders.
/// Useful while loading list-based content like cards or tiles.
class SkeletonList extends StatelessWidget {
  final int itemCount;
  final double itemHeight;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  const SkeletonList({
    super.key,
    this.itemCount = 4,
    this.itemHeight = 120,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadius.lg)),
  });

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: padding,
      sliver: SliverList.separated(
        itemBuilder: (context, index) => Shimmer(
          width: double.infinity,
          height: itemHeight,
          borderRadius: borderRadius,
        ),
        separatorBuilder: (_, __) => const SizedBox(height: 16),
        itemCount: itemCount,
      ),
    );
  }
}
