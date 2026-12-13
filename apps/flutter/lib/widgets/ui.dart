import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';

class Panel extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const Panel({super.key, this.title, this.trailing, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.border),
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title!,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Palette.text),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

enum ButtonKind { primary, ghost, danger }

class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final IconData? icon;
  final bool compact;

  const AppButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = ButtonKind.ghost,
    this.icon,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final (Color background, Color foreground, Color? border) = switch (kind) {
      ButtonKind.primary => (Palette.accent, Palette.bg, null),
      ButtonKind.danger => (const Color(0x22FB7185), Palette.bad, const Color(0x66FB7185)),
      ButtonKind.ghost => (Palette.panelRaised, Palette.text, Palette.border),
    };
    final style = TextButton.styleFrom(
      backgroundColor: enabled ? background : background.withValues(alpha: 0.35),
      foregroundColor: enabled ? foreground : Palette.faint,
      disabledForegroundColor: Palette.faint,
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: compact ? 6 : 9),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: border ?? Colors.transparent),
      ),
      textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
    );
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 14), const SizedBox(width: 6)],
        Text(label),
      ],
    );
    return TextButton(
      style: style,
      onPressed: onPressed,
      child: child,
    );
  }
}

class ErrorNote extends StatelessWidget {
  final String? error;

  const ErrorNote(this.error, {super.key});

  @override
  Widget build(BuildContext context) {
    if (error == null || error!.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(error!, style: const TextStyle(color: Palette.bad, fontSize: 12)),
    );
  }
}

enum Tone { neutral, good, warn, bad }

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? hint;
  final Tone tone;

  const StatTile({super.key, required this.label, required this.value, this.hint, this.tone = Tone.neutral});

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      Tone.good => Palette.good,
      Tone.warn => Palette.warn,
      Tone.bad => Palette.bad,
      Tone.neutral => Palette.text,
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 10, letterSpacing: 0.6, color: Palette.faint)),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: color)),
          if (hint != null) ...[
            const SizedBox(height: 3),
            Text(hint!, style: const TextStyle(fontSize: 11, color: Palette.muted), maxLines: 2),
          ],
        ],
      ),
    );
  }
}

class Sparkline extends StatelessWidget {
  final List<double> values;
  final double? maxValue;
  final Color color;
  final double height;

  const Sparkline({
    super.key,
    required this.values,
    this.maxValue,
    this.color = Palette.accent,
    this.height = 96,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SparkPainter(values, maxValue, color)),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final double? maxValue;
  final Color color;

  /// The live history lists are appended to in place, so the painter keeps its
  /// own snapshot; comparing two references to the same growing list would
  /// always say "nothing changed" and leave the graph frozen.
  _SparkPainter(List<double> values, this.maxValue, this.color)
      : values = List<double>.of(values, growable: false);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Palette.border.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (values.length < 2) return;
    var max = maxValue ?? values.reduce(math.max);
    if (max <= 0) max = 1;
    final dx = size.width / (values.length - 1);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = dx * i;
      final y = size.height - (values[i].clamp(0, max) / max) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()..shader = LinearGradient(colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.02)]).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.maxValue != maxValue || old.color != color || !listEquals(old.values, values);
}

class LabeledSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  const LabeledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChanged,
    this.divisions,
  });

  @override
  Widget build(BuildContext context) {
    final safeMax = math.max(max, min + 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, color: Palette.muted))),
            Text(format(value), style: const TextStyle(fontSize: 12.5, color: Palette.text, fontWeight: FontWeight.w600)),
          ],
        ),
        Slider(
          value: value.clamp(min, safeMax),
          min: min,
          max: safeMax,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class ToggleRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const ToggleRow({super.key, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, color: Palette.muted))),
        Switch(value: value, onChanged: onChanged, activeThumbColor: Palette.accent),
      ],
    );
  }
}

class Tag extends StatelessWidget {
  final String text;
  final Color color;

  const Tag(this.text, {super.key, this.color = Palette.muted});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(5)),
      child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

class EmptyHint extends StatelessWidget {
  final String text;

  const EmptyHint(this.text, {super.key});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(text, style: const TextStyle(fontSize: 12.5, color: Palette.muted)));
}

class Muted extends StatelessWidget {
  final String text;
  final double size;

  const Muted(this.text, {super.key, this.size = 11.5});

  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(fontSize: size, color: Palette.muted));
}

/// Table-like row used by the offer, instance and ledger lists.
class TableRowLayout extends StatelessWidget {
  final List<Widget> cells;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;

  const TableRowLayout({super.key, required this.cells, this.padding = const EdgeInsets.symmetric(vertical: 8), this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: padding,
        color: color,
        child: Row(children: cells),
      ),
    );
  }
}

Widget headerCell(String text, {int flex = 1, TextAlign align = TextAlign.left}) => Expanded(
      flex: flex,
      child: Text(
        text.toUpperCase(),
        textAlign: align,
        style: const TextStyle(fontSize: 10, letterSpacing: 0.5, color: Palette.faint),
      ),
    );

Widget cell(String text, {int flex = 1, TextAlign align = TextAlign.left, Color? color, bool mono = false}) => Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: align,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          color: color ?? Palette.text,
          fontFamily: mono ? 'Menlo' : null,
          fontFamilyFallback: mono ? const ['Consolas', 'monospace'] : null,
        ),
      ),
    );
