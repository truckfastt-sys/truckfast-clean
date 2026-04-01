import 'package:flutter/material.dart';
import 'package:truckfastapp/theme.dart';

/// A modern, reusable empty state widget with icon, title, message and actions.
///
/// Usage:
/// EmptyState(
///   icon: Icons.search_off,
///   title: 'Nada encontrado',
///   message: 'Tente outras palavras-chave.',
///   primaryAction: EmptyStateAction(label: 'Tentar novamente', onPressed: onRetry),
/// )
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final EmptyStateAction? primaryAction;
  final EmptyStateAction? secondaryAction;
  final EdgeInsetsGeometry padding;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.primaryAction,
    this.secondaryAction,
    this.padding = const EdgeInsets.all(24),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: Padding(
        padding: padding,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: theme.dividerColor.withValues(alpha: 0.2)),
                ),
                child: Icon(icon, size: 34, color: cs.primary),
              ),
              const SizedBox(height: 12),
              Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700), textAlign: TextAlign.center),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(message!, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
              ],
              if (primaryAction != null || secondaryAction != null) ...[
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (secondaryAction != null)
                      OutlinedButton.icon(
                        onPressed: secondaryAction!.onPressed,
                        icon: Icon(secondaryAction!.icon ?? Icons.arrow_back, color: theme.colorScheme.primary),
                        label: Text(secondaryAction!.label),
                      ),
                    if (secondaryAction != null && primaryAction != null) const SizedBox(width: 12),
                    if (primaryAction != null)
                      FilledButton.icon(
                        onPressed: primaryAction!.onPressed,
                        icon: Icon(primaryAction!.icon ?? Icons.add, color: theme.colorScheme.onPrimary),
                        label: Text(primaryAction!.label),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class EmptyStateAction {
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  const EmptyStateAction({required this.label, required this.onPressed, this.icon});
}
