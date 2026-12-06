import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Shared building blocks in the RecKip Pass / RecKip Spend style.

/// Big page title used at the top of tab screens (no app bar).
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const [], this.titleTrailing});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Shown right after the title (e.g. a business cards button next to a name).
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(subtitle!, style: TextStyle(color: c.muted, fontSize: 14, fontWeight: FontWeight.w500)),
              ),
            if (titleTrailing == null)
              Text(title, style: Theme.of(context).textTheme.headlineLarge)
            else
              Row(children: [
                Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.headlineLarge)),
                const SizedBox(width: 10),
                titleTrailing!,
              ]),
          ]),
        ),
        for (final a in actions) Padding(padding: const EdgeInsets.only(left: 8), child: a),
      ]),
    );
  }
}

/// Small grey section label above a group.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Row(children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: context.c.muted),
            ),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// White rounded card holding rows separated by hairlines.
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.padding = EdgeInsets.zero});
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) items.add(Divider(height: 1, thickness: 1, color: c.line));
      items.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items)),
      ),
    );
  }
}

/// A row inside a [Group].
class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.titleColor,
    this.chevron = false,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 58),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: titleColor ?? c.ink)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.muted)),
                  ),
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            if (chevron) ...[const SizedBox(width: 6), Icon(Icons.chevron_right_rounded, color: c.muted, size: 22)],
          ]),
        ),
      ),
    );
  }
}

/// Rounded square with a tinted background and an icon.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.color, this.size = 40, this.danger = false});
  final IconData icon;
  final Color? color;
  final double size;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = danger ? c.bad : (color ?? c.accent);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: danger ? c.badSoft : fg.withValues(alpha: dark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: fg, size: size * 0.52),
    );
  }
}

enum Tone { good, warn, bad, accent, muted }

(Color fg, Color bg) toneColors(BuildContext context, Tone t) {
  final c = context.c;
  return switch (t) {
    Tone.good => (c.good, c.goodSoft),
    Tone.warn => (c.warn, c.warnSoft),
    Tone.bad => (c.bad, c.badSoft),
    Tone.accent => (c.accentInk, c.accentSoft),
    Tone.muted => (c.muted, c.surface2),
  };
}

/// Small status pill.
class AppBadge extends StatelessWidget {
  const AppBadge(this.text, {super.key, this.tone = Tone.muted});
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w600)),
    );
  }
}

/// Coloured notice with an icon, e.g. "3 documents need attention".
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({super.key, required this.icon, required this.title, this.subtitle, this.tone = Tone.warn, this.onTap});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Tone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (fg, bg) = toneColors(context, tone);
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: fg.withValues(alpha: 0.3)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: c.bg, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                if (subtitle != null)
                  Text(subtitle!, style: TextStyle(fontSize: 13, color: c.muted)),
              ]),
            ),
            if (onTap != null) Icon(Icons.chevron_right_rounded, color: c.muted),
          ]),
        ),
      ),
    );
  }
}

/// Big number with a label (summary tiles on Home).
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.value, required this.label, this.tone, this.onTap});
  final String value;
  final String label;
  final Tone? tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (fg, bg) = tone == null ? (c.ink, c.surface) : toneColors(context, tone!);
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tone == null ? c.line : Colors.transparent),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: TextStyle(fontFamily: headingFont, fontSize: 28, fontWeight: FontWeight.w700, color: fg, height: 1.1)),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 13, color: tone == null ? c.muted : fg)),
          ]),
        ),
      ),
    );
  }
}

/// Square icon button with a hairline border (header actions).
class IconBtn extends StatelessWidget {
  const IconBtn({super.key, required this.icon, required this.tooltip, required this.onPressed, this.accent = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 22, color: accent ? c.accent : c.ink)),
        ),
      ),
    );
  }
}

/// Page body that uses the full window width, with roomier padding on
/// wide screens (web, tablets).
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.padding, this.controller});
  final List<Widget> children;
  final EdgeInsets? padding;
  final ScrollController? controller;

  static bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final base = padding ?? const EdgeInsets.fromLTRB(18, 12, 18, 110);
    final p = wide ? base.copyWith(left: 36, right: 36, top: base.top + 12) : base;
    return ListView(controller: controller, padding: p, children: children);
  }
}

/// Lays fields out in two columns on wide screens, one column on phones.
class FieldGrid extends StatelessWidget {
  const FieldGrid({super.key, required this.children, this.gap = 14, this.minColumnWidth = 340});
  final List<Widget> children;
  final double gap;
  final double minColumnWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cols = (box.maxWidth / minColumnWidth).floor().clamp(1, 3);
        if (cols == 1) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
          ]);
        }
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final c in children) SizedBox(width: w, child: c)]);
      });
}

/// RecKip Vault mark with soft accent rings (lock and welcome screens).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 96});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // RecKip Vault app icon (RecKip "Card stack" brand), painted so it stays
    // sharp at any size.
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.25),
        boxShadow: [
          BoxShadow(color: c.accent.withValues(alpha: 0.08), spreadRadius: 10),
          BoxShadow(color: c.accent.withValues(alpha: 0.04), spreadRadius: 22),
        ],
      ),
      child: CustomPaint(size: Size.square(size), painter: const _VaultMarkPainter()),
    );
  }
}

/// Draws the RecKip Vault icon on a 64 x 64 grid scaled to the canvas:
/// violet tile, soft back card, white front card with an ID-card glyph.
class _VaultMarkPainter extends CustomPainter {
  const _VaultMarkPainter();

  static const _violet = Color(0xFF7048E8);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64, size.height / 64);
    RRect r(double x, double y, double w, double h, double rad) =>
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(rad));
    canvas.drawRRect(r(0, 0, 64, 64, 16), Paint()..color = _violet);
    canvas.drawRRect(r(16, 13, 38, 28, 7), Paint()..color = Colors.white.withValues(alpha: 0.38));
    canvas.drawRRect(r(10, 22, 38, 28, 7), Paint()..color = Colors.white);
    canvas.drawCircle(const Offset(19.5, 35.5), 4.5, Paint()..color = _violet);
    final line = Paint()
      ..color = _violet
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(29, 33), const Offset(40, 33), line);
    canvas.drawLine(const Offset(29, 39), const Offset(36, 39), line);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}


/// A coloured header panel with soft background graphics (circles and a large
/// faded icon). Used at the top of profiles and record types.
class ColorHero extends StatelessWidget {
  const ColorHero({super.key, required this.color, required this.child, this.icon, this.padding = const EdgeInsets.fromLTRB(20, 22, 20, 20)});
  final Color color;
  final Widget child;
  final IconData? icon;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final a = Color.alphaBlend(color.withValues(alpha: dark ? 0.34 : 0.20), c.surface);
    final b = Color.alphaBlend(color.withValues(alpha: dark ? 0.14 : 0.06), c.surface);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]),
        border: Border.all(color: color.withValues(alpha: dark ? 0.4 : 0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned(top: -50, right: -30, child: _blob(color.withValues(alpha: dark ? 0.22 : 0.14), 160)),
        Positioned(bottom: -60, left: -40, child: _blob(color.withValues(alpha: dark ? 0.16 : 0.09), 150)),
        Positioned(top: 30, left: 120, child: _blob(Colors.white.withValues(alpha: dark ? 0.04 : 0.35), 46)),
        if (icon != null)
          Positioned(right: -10, bottom: -16, child: Icon(icon, size: 120, color: color.withValues(alpha: dark ? 0.16 : 0.10))),
        Padding(padding: padding, child: child),
      ]),
    );
  }

  static Widget _blob(Color col, double size) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: col, shape: BoxShape.circle));
}

/// A small rounded pill with a number and a label, for hero panels.
class HeroStat extends StatelessWidget {
  const HeroStat({super.key, required this.value, required this.label, required this.color, this.onTap});
  final String value;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: c.surface.withValues(alpha: dark ? 0.55 : 0.75),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(children: [
            Text(value, style: TextStyle(fontFamily: headingFont, fontSize: 20, fontWeight: FontWeight.w700, color: dark ? Color.lerp(color, Colors.white, 0.5) : color)),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: 12, color: c.muted, fontWeight: FontWeight.w500))),
          ]),
        ),
      ),
    );
  }
}
