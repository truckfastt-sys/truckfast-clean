import 'package:flutter/material.dart';
import 'package:truckfastapp/components/shimmer.dart';
import 'package:truckfastapp/theme.dart';

/// SkeletonRow displays a horizontal row of shimmering card placeholders.
/// Useful for carousel-style lists (e.g., auctions).
class SkeletonRow extends StatelessWidget {
  final int itemCount;
  final double itemWidth;
  final double itemHeight;
  final EdgeInsetsGeometry padding;

  const SkeletonRow({super.key, this.itemCount = 3, this.itemWidth = 280, this.itemHeight = 320, this.padding = const EdgeInsets.symmetric(horizontal: 16)});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: SizedBox(
        height: itemHeight,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: itemCount,
          separatorBuilder: (_, __) => const SizedBox(width: 16),
          itemBuilder: (context, index) {
            return SizedBox(
              width: itemWidth,
              child: Card(
                elevation: 0,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  side: BorderSide(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.4)),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Compact variant for very tight heights to avoid vertical overflow
                    if (constraints.maxHeight < 100) {
                      return const Shimmer();
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Expanded(flex: 3, child: Shimmer()),
                        Expanded(
                          flex: 2,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                              child: LayoutBuilder(
                                builder: (context, inner) {
                                  // When the allocated height for the details section is very tight,
                                  // render a compact variant to avoid RenderFlex overflow.
                                  if (inner.maxHeight < 80) {
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Shimmer(width: itemWidth * 0.5, height: 10, borderRadius: BorderRadius.circular(6)),
                                        const SizedBox(height: 6),
                                        Shimmer(width: itemWidth * 0.35, height: 10, borderRadius: BorderRadius.circular(6)),
                                      ],
                                    );
                                  }
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.start,
                                    children: [
                                      Shimmer(width: itemWidth * 0.6, height: 12, borderRadius: BorderRadius.circular(6)),
                                      const SizedBox(height: 6),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Shimmer(width: itemWidth * 0.4, height: 10, borderRadius: BorderRadius.circular(6)),
                                          const SizedBox(height: 6),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Shimmer(width: 80, height: 16, borderRadius: BorderRadius.circular(6)),
                                              Shimmer(width: 60, height: 10, borderRadius: BorderRadius.circular(6)),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ],
                                  );
                                },
                              ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
