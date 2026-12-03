import 'package:flutter/material.dart';

import '../../core/theme.dart';

class HomeStat {
  const HomeStat({required this.value, required this.label, required this.icon, required this.color, this.onTap});
  final int value;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
}

/// The coloured tiles under the search bar: all the same size, 2 × 2 on
/// phones and 4 in a row on wider screens.
class HomeStats extends StatelessWidget {
  const HomeStats({super.key, required this.tiles});
  final List<HomeStat> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cols = box.maxWidth < 560 ? 2 : 4;
        const gap = 10.0;
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final t in tiles) SizedBox(width: w, height: 104, child: _Tile(t)),
        ]);
      });
}

class _Tile extends StatelessWidget {
  const _Tile(this.t);
  final HomeStat t;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = Color.alphaBlend(t.color.withValues(alpha: dark ? 0.22 : 0.10), c.surface);
    final ink = dark ? Color.lerp(t.color, Colors.white, 0.45)! : t.color;
    return Material(
      color: tint,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: t.color.withValues(alpha: dark ? 0.35 : 0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: t.onTap,
        child: Stack(children: [
          // Large faded icon as a background graphic.
          Positioned(
            right: -14,
            bottom: -18,
            child: Icon(t.icon, size: 86, color: t.color.withValues(alpha: dark ? 0.18 : 0.10)),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: t.color, borderRadius: BorderRadius.circular(9)),
                  child: Icon(t.icon, size: 17, color: Colors.white),
                ),
                const Spacer(),
                Icon(Icons.chevron_right_rounded, size: 18, color: ink.withValues(alpha: 0.7)),
              ]),
              const Spacer(),
              Text('${t.value}',
                  style: TextStyle(fontFamily: headingFont, fontSize: 26, fontWeight: FontWeight.w700, color: ink, height: 1.05)),
              const SizedBox(height: 2),
              Text(t.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ink.withValues(alpha: 0.85))),
            ]),
          ),
        ]),
      ),
    );
  }
}
