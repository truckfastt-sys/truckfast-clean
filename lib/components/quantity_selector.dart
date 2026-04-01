import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:truckfastapp/theme.dart';

/// A compact quantity stepper with - and + buttons.
/// Keeps a minimum of 1 and optional maximum.
class QuantitySelector extends StatefulWidget {
  const QuantitySelector({super.key, this.initial = 1, this.min = 1, this.max, this.onChanged});

  final int initial;
  final int min;
  final int? max;
  final ValueChanged<int>? onChanged;

  @override
  State<QuantitySelector> createState() => _QuantitySelectorState();
}

class _QuantitySelectorState extends State<QuantitySelector> {
  late int _value;

  @override
  void initState() {
    super.initState();
    _value = widget.initial < widget.min ? widget.min : widget.initial;
    if (widget.max != null && _value > widget.max!) _value = widget.max!;
  }

  void _set(int v, {bool haptic = true}) {
    final min = widget.min;
    final max = widget.max;
    int next = v < min ? min : v;
    if (max != null && next > max) next = max;
    if (next != _value) {
      setState(() => _value = next);
      widget.onChanged?.call(_value);
      if (haptic) {
        // Gentle feedback for a pleasant stepper interaction
        HapticFeedback.selectionClick();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: Border.all(color: colorScheme.outline.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            iconSize: 18,
            style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            onPressed: _value > widget.min ? () => _set(_value - 1) : null,
            onLongPress: _value > widget.min ? () => _set(_value - 5) : null,
            icon: Icon(Icons.remove_circle_outline, color: colorScheme.primary),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: FadeTransition(opacity: anim, child: child)),
              child: Text(
                '$_value',
                key: ValueKey(_value),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            iconSize: 18,
            style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            onPressed: () => _set(_value + 1),
            onLongPress: () => _set(_value + 5),
            icon: Icon(Icons.add_circle_outline, color: colorScheme.primary),
          ),
        ],
      ),
    );
  }
}
