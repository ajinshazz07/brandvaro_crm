import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/i18n/app_language.dart';

String fmt(int n) => NumberFormat.decimalPattern('en_IN').format(n);

/// Text styles from the Figma file.
class Ds {
  static const _tab = [FontFeature.tabularFigures()];
  static TextStyle _s(double size, int w, Color c, {double ls = 0, double? h}) => TextStyle(
        fontFamily: 'Inter', fontSize: size, fontWeight: FontWeight.values[w ~/ 100 - 1],
        fontVariations: [FontVariation.weight(w.toDouble())], color: c, letterSpacing: ls, height: h, fontFeatures: _tab);
  static TextStyle title(BuildContext c) => _s(24, 600, c.colors.text, ls: -0.3, h: 1.25);
  static TextStyle cardTitle(BuildContext c, [Color? k]) => _s(18, 600, k ?? c.colors.text, h: 1.3);
  static TextStyle section(BuildContext c, [Color? k]) => _s(11, 500, k ?? c.colors.muted, ls: 2, h: 1.45);
  static TextStyle label(BuildContext c, [Color? k]) => _s(11, 500, k ?? c.colors.muted, ls: 0.6, h: 1.35);
  static TextStyle value(BuildContext c, [Color? k]) => _s(28, 700, k ?? c.colors.text, ls: -0.3, h: 1.2);
  static TextStyle body(BuildContext c, [Color? k]) => _s(14, 500, k ?? c.colors.text, h: 1.4);
  static TextStyle caption(BuildContext c, [Color? k]) => _s(12, 500, k ?? c.colors.muted, h: 1.35);
}

/// Card with border; tappable when [onTap] is given (gold when pressed).
class Panel extends StatelessWidget {
  final Widget child;
  final Color? tone; // tinted background and edge
  final bool edgeOnly;
  final VoidCallback? onTap;
  final String? semantics;
  const Panel({super.key, required this.child, this.tone, this.edgeOnly = false, this.onTap, this.semantics});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(12);
    final content = Padding(padding: const EdgeInsets.all(16), child: child);
    return Semantics(
      container: true,
      button: onTap != null,
      label: semantics,
      excludeSemantics: semantics != null,
      onTap: semantics != null ? onTap : null,
      child: Material(
        color: tone == null || edgeOnly ? c.card : Color.alphaBlend(tone!.withValues(alpha: 0.10), c.card),
        shape: RoundedRectangleBorder(
            borderRadius: radius, side: BorderSide(color: tone == null ? c.border : tone!.withValues(alpha: 0.45))),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? content
            : InkWell(
                onTap: onTap,
                highlightColor: c.gold.withValues(alpha: 0.14),
                splashColor: c.gold.withValues(alpha: 0.10),
                child: content),
      ),
    );
  }
}

/// Equal-height rows of [columns] items.
class Tiles extends StatelessWidget {
  final int columns;
  final List<Widget> children;
  const Tiles({super.key, required this.columns, required this.children});

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < children.length; i += columns) ...[
          if (i > 0) const SizedBox(height: 12),
          if (columns == 1)
            SizedBox(width: double.infinity, child: children[i])
          else
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var k = 0; k < columns; k++) ...[
                  if (k > 0) const SizedBox(width: 12),
                  Expanded(child: i + k < children.length ? children[i + k] : const SizedBox.shrink()),
                ],
              ]),
            ),
        ],
      ]);
}

/// Trailing value: never pushes the row wider than the screen.
class Trail extends StatelessWidget {
  final Widget child;
  final double max;
  const Trail(this.child, {super.key, this.max = 110});
  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max),
        child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: child),
      );
}

class Skeleton extends StatelessWidget {
  final double width, height;
  const Skeleton({super.key, this.width = 64, this.height = 28});
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
              width: width, height: height,
              decoration: BoxDecoration(color: context.colors.secondary, borderRadius: BorderRadius.circular(6))),
        ),
      );
}

class Pill extends StatelessWidget {
  final String text;
  final Color tone, color;
  const Pill(this.text, {super.key, required this.tone, required this.color});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
            color: tone.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(99), border: Border.all(color: tone.withValues(alpha: 0.4))),
        child: Text(text, style: Ds.caption(context, color)),
      );
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Semantics(header: true, child: Text(text.toUpperCase(), style: Ds.section(context))),
      );
}

/// Small heading with icon inside a card.
class CardHead extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;
  final String? trailing;
  const CardHead(this.text, this.icon, this.color, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text.toUpperCase(), style: Ds.label(context))),
        if (trailing != null) Trail(Text(trailing!, style: Ds.caption(context)), max: 60),
      ]);
}

class EmptyNote extends StatelessWidget {
  final String text;
  const EmptyNote(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(child: Text(text, textAlign: TextAlign.center, style: Ds.body(context, context.colors.muted))),
      );
}

/// Number tile. [value] null = unknown ("—"); [loading] = first load.
class KpiTile extends StatelessWidget {
  final String label;
  final String? value;
  final IconData icon;
  final Color color;
  final Color? iconColor;
  final bool loading;
  final String? help;
  final VoidCallback? onTap;
  const KpiTile(
      {super.key, required this.label, required this.value, required this.icon, required this.color, this.iconColor,
      this.loading = false, this.help, this.onTap});

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(
          child: Panel(
            onTap: onTap,
            semantics: '${tr(label)}: ${loading ? 'loading' : value ?? 'not available'}',
            child: const SizedBox.expand(),
          ),
        ),
        // The tile underneath handles taps; only the info icon is on top of it.
        Padding(
          padding: const EdgeInsets.all(16),
          child: IgnorePointer(
            ignoring: help == null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: IgnorePointer(child: ExcludeSemantics(child: Text(tr(label).toUpperCase(), style: Ds.label(context))))),
                  if (help != null)
                    Tooltip(
                      message: help!,
                      triggerMode: TooltipTriggerMode.tap,
                      showDuration: const Duration(seconds: 4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.info_outline, size: 16, color: context.colors.muted),
                      ),
                    ),
                  IgnorePointer(child: Icon(icon, size: 20, color: iconColor ?? context.colors.muted)),
                ]),
                const SizedBox(height: 14),
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: loading
                        ? const Skeleton()
                        : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value ?? '—', style: Ds.value(context, color))),
                  ),
                ),
              ],
            ),
          ),
        ),
      ]);
}

class TrendPainter extends CustomPainter {
  final List<int> values;
  final Color line, grid;
  final bool bars;
  const TrendPainter(this.values, this.line, this.grid, {required this.bars});

  @override
  void paint(Canvas canvas, Size size) {
    final g = Paint()..color = grid..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), g);
    }
    if (values.isEmpty) return;
    final top = values.fold(1, (a, b) => a > b ? a : b);
    double y(int v) => size.height - (size.height - 4) * v / top;
    if (bars) {
      final slot = size.width / values.length;
      final p = Paint()..color = line;
      for (var i = 0; i < values.length; i++) {
        if (values[i] == 0) continue;
        canvas.drawRRect(
            RRect.fromLTRBAndCorners(i * slot + slot * 0.2, y(values[i]), (i + 1) * slot - slot * 0.2, size.height,
                topLeft: const Radius.circular(3), topRight: const Radius.circular(3)),
            p);
      }
      return;
    }
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? 0.0 : size.width * i / (values.length - 1);
      i == 0 ? path.moveTo(x, y(values[i])) : path.lineTo(x, y(values[i]));
    }
    canvas.drawPath(path, Paint()..color = line..style = PaintingStyle.stroke..strokeWidth = 2..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(TrendPainter o) => o.values != values || o.line != line || o.grid != grid;
}
