import 'dart:convert';
import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:truckfastapp/components/shimmer.dart';

/// AppImage renders an image from either a network URL or a local asset path.
/// - If [imageUrl] starts with http/https, it uses Image.network
/// - Otherwise, it uses Image.asset
/// A consistent placeholder is shown on error.
class AppImage extends StatelessWidget {
  final String imageUrl;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final BorderRadius? borderRadius;
  final int maxDataUrlCacheEntries;

  const AppImage({super.key, required this.imageUrl, this.fit = BoxFit.cover, this.alignment = Alignment.center, this.borderRadius, this.maxDataUrlCacheEntries = 40});

  bool get _isNetwork => imageUrl.startsWith('http://') || imageUrl.startsWith('https://');
  bool get _isDataUrl => imageUrl.startsWith('data:image');

  @override
  Widget build(BuildContext context) {
    final placeholder = _Placeholder(borderRadius: borderRadius);

    if (imageUrl.isEmpty) return placeholder;

    if (_isDataUrl) {
      return LayoutBuilder(builder: (context, constraints) {
        try {
          // Important for iOS performance: avoid decoding base64 on every rebuild.
          // Cache a limited number of decoded images in-memory.
          _DataUrlImageCache.instance.maxEntries = maxDataUrlCacheEntries;
          final bytes = _DataUrlImageCache.instance.getOrDecode(imageUrl);

          final dpr = MediaQuery.devicePixelRatioOf(context);
          final cacheWidth = constraints.hasBoundedWidth ? (constraints.maxWidth * dpr).round() : null;
          final cacheHeight = constraints.hasBoundedHeight ? (constraints.maxHeight * dpr).round() : null;

          return _fadeIn(
              Image.memory(
                bytes,
                fit: fit,
                alignment: alignment,
                filterQuality: FilterQuality.low,
                gaplessPlayback: true,
                cacheWidth: cacheWidth,
                cacheHeight: cacheHeight,
                errorBuilder: (context, error, stackTrace) => placeholder,
              ),
              borderRadius);
        } catch (e) {
          debugPrint('AppImage: Failed to decode data URL: $e');
          return placeholder;
        }
      });
    }

    if (_isNetwork) {
      return ClipRRect(
        borderRadius: borderRadius ?? BorderRadius.zero,
        child: Image.network(
          imageUrl,
          fit: fit,
          alignment: alignment,
          filterQuality: FilterQuality.low,
          gaplessPlayback: true,
          // Show shimmer while bytes load
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return _fadeIn(child, borderRadius);
            return placeholder;
          },
          errorBuilder: (context, error, stackTrace) => placeholder,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded) return child;
            if (frame == null) return placeholder;
            return _fadeIn(child, borderRadius);
          },
        ),
      );
    }
    return _fadeIn(Image.asset(
      imageUrl,
      fit: fit,
      alignment: alignment,
      filterQuality: FilterQuality.low,
      errorBuilder: (context, error, stackTrace) => placeholder,
    ), borderRadius);
  }
}

class _DataUrlImageCache {
  _DataUrlImageCache._();
  static final _DataUrlImageCache instance = _DataUrlImageCache._();

  // LRU cache: access-order via remove+reinsert.
  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap<String, Uint8List>();
  int maxEntries = 40;

  Uint8List getOrDecode(String dataUrl) {
    final existing = _cache.remove(dataUrl);
    if (existing != null) {
      _cache[dataUrl] = existing;
      return existing;
    }

    final commaIdx = dataUrl.indexOf(',');
    if (commaIdx == -1) throw const FormatException('Invalid data URL (missing comma)');
    final b64 = dataUrl.substring(commaIdx + 1);
    final bytes = base64Decode(b64);
    _cache[dataUrl] = bytes;

    // Evict least-recently used.
    while (_cache.length > maxEntries && _cache.isNotEmpty) {
      _cache.remove(_cache.keys.first);
    }
    return bytes;
  }
}

/// Private placeholder with shimmer and a fallback icon for errors
class _Placeholder extends StatelessWidget {
  final BorderRadius? borderRadius;
  const _Placeholder({this.borderRadius});

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.zero;
    return Stack(
      fit: StackFit.expand,
      children: [
        Shimmer(borderRadius: radius),
        Align(
          alignment: Alignment.center,
          child: Icon(
            Icons.image_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        )
      ],
    );
  }
}

Widget _fadeIn(Widget child, BorderRadius? radius) {
  return TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOut,
    builder: (context, value, _) => ClipRRect(
      borderRadius: radius ?? BorderRadius.zero,
      child: Opacity(opacity: value, child: child),
    ),
  );
}
