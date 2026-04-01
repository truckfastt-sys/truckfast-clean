import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/nav.dart';

/// Small inline notice with a tappable link to the Privacy Policy.
/// Use on auth screens and other public pages.
class PrivacyConsentNotice extends StatelessWidget {
  const PrivacyConsentNotice({super.key, this.center = true, this.showButton = false});

  /// Whether to center the whole notice; defaults to true for auth screens.
  final bool center;
  /// When true, also shows a dedicated button to open the Privacy Policy.
  final bool showButton;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final baseStyle = textTheme.bodySmall?.copyWith(color: colorScheme.onSurface.withValues(alpha: 0.8));
    final linkStyle = baseStyle?.copyWith(color: colorScheme.primary, fontWeight: FontWeight.w600, decoration: TextDecoration.underline);

    final inline = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(Icons.privacy_tip_outlined, size: 18, color: colorScheme.primary),
        const SizedBox(width: 8),
        Flexible(
          child: RichText(
            textAlign: TextAlign.start,
            text: TextSpan(
              style: baseStyle,
              children: [
                const TextSpan(text: 'Ao usar o app, você concorda com nossa '),
                TextSpan(
                  text: 'Política de Privacidade',
                  style: linkStyle,
                  recognizer: (TapGestureRecognizer()
                    ..onTap = () {
                      context.push(AppRoutes.privacy);
                    }),
                ),
                const TextSpan(text: '.'),
              ],
            ),
          ),
        ),
      ],
    );

    Widget content = inline;
    if (showButton) {
      content = Column(
        crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          inline,
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => context.push(AppRoutes.privacy),
            icon: Icon(Icons.open_in_new, size: 18, color: colorScheme.primary),
            label: const Text('Abrir Política de Privacidade'),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: center ? Center(child: content) : content,
    );
  }
}
