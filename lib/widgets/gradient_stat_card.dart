import 'package:flutter/material.dart';
import 'motion.dart';

/// Solid badge color for an income-side [StatItemData] (e.g. Ongkos,
/// Tip, Pemasukan).
const Color kStatIncomeColor = Color(0xFF43A047);

/// Solid badge color for an expense-side [StatItemData] (e.g. BBM,
/// Pengeluaran).
const Color kStatExpenseColor = Color(0xFFE53935);

/// One figure in the row at the bottom of a [HeroCard].
class StatItemData {
  final IconData icon;
  final String label;
  final double value;

  /// Fill of the icon's badge; the text stays white so it's always
  /// readable. Defaults to translucent white.
  final Color? color;

  const StatItemData({required this.icon, required this.label, required this.value, this.color});
}

/// The blue card on top of every main page, with [stats] in a lighter
/// panel at the bottom.
class HeroCard extends StatelessWidget {
  final List<Widget> children;
  final List<StatItemData> stats;

  /// Masks the amounts in [stats].
  final bool hidden;

  const HeroCard({super.key, required this.children, this.stats = const [], this.hidden = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The dark theme's primary is too pale for white text.
    final base = Theme.of(context).brightness == Brightness.dark ? scheme.primaryContainer : scheme.primary;
    Widget circle(double size) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.06)),
        );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [base, Color.lerp(base, Colors.lightBlue, 0.35)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Stack(
        children: [
          Positioned(top: -50, right: -30, child: circle(150)),
          Positioned(top: 30, right: 70, child: circle(80)),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...children,
                if (stats.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 16),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        for (final (i, s) in stats.indexed) ...[
                          if (i > 0) Container(width: 1, height: 30, color: Colors.white24),
                          Expanded(child: _StatItem(data: s, hidden: hidden)),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Main figure of a [HeroCard]; shrinks rather than overflowing.
class HeroAmount extends StatelessWidget {
  final double value;
  final bool hidden;

  const HeroAmount(this.value, {super.key, this.hidden = false});

  static const _style = TextStyle(color: Colors.white, fontSize: 30);

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: hidden ? const Text('Rp ••••••', style: _style) : AnimatedAmount(value, style: _style),
      );
}

/// Title, one main figure, and [stats] — the header of most pages.
class GradientStatCard extends StatelessWidget {
  final String title;
  final double mainValue;
  final String? subtitle;
  final List<StatItemData> stats;

  /// [mainValue] from the previous period of the same length (e.g.
  /// yesterday when viewing "Hari ini"). When given and different from
  /// [mainValue], a small trending-up/down arrow is shown next to it.
  final double? previousValue;

  /// State of the eye icon at the right edge (open = on), used on the Grab
  /// tab to subtract BBM and Makan.
  final bool? toggleOn;
  final VoidCallback? onToggle;
  final String? toggleTooltip;

  /// When given, the toggle is this icon right beside the title (tapping
  /// either one works) instead of an eye at the right edge.
  final IconData? toggleIcon;

  /// Masks every amount on the card.
  final bool hidden;

  /// When given, shows an eye icon that flips [hidden].
  final VoidCallback? onToggleHidden;

  const GradientStatCard({
    super.key,
    required this.title,
    required this.mainValue,
    this.stats = const [],
    this.subtitle,
    this.previousValue,
    this.toggleOn,
    this.onToggle,
    this.toggleTooltip,
    this.toggleIcon,
    this.hidden = false,
    this.onToggleHidden,
  });

  @override
  Widget build(BuildContext context) {
    final soft = Colors.white.withValues(alpha: 0.85);
    final titleText = Text(title, style: TextStyle(color: soft, fontSize: 13));
    final previous = previousValue;
    return HeroCard(
      stats: stats,
      hidden: hidden,
      children: [
        Row(
          children: [
            if (onToggle != null && toggleIcon != null)
              Tooltip(
                message: toggleTooltip ?? '',
                child: InkWell(
                  onTap: onToggle,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [titleText, const SizedBox(width: 6), Icon(toggleIcon, size: 18, color: soft)],
                    ),
                  ),
                ),
              )
            else
              Expanded(child: titleText),
            if (onToggle != null && toggleIcon == null)
              _iconButton(
                toggleTooltip ?? '',
                (toggleOn ?? true) ? Icons.visibility : Icons.visibility_outlined,
                18,
                onToggle!,
              ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Flexible(
              fit: onToggleHidden != null ? FlexFit.tight : FlexFit.loose,
              child: HeroAmount(mainValue, hidden: hidden),
            ),
            if (!hidden && previous != null && previous != mainValue) ...[
              const SizedBox(width: 8),
              Icon(
                mainValue > previous ? Icons.trending_up : Icons.trending_down,
                size: 22,
                color: mainValue > previous ? const Color(0xFFB9F6CA) : const Color(0xFFFFCDD2),
              ),
            ],
            // Pinned to the right edge, so it stays put however wide the
            // amount is.
            if (onToggleHidden != null)
              _iconButton(
                hidden ? 'Tampilkan nominal' : 'Sembunyikan nominal',
                hidden ? Icons.visibility_off : Icons.visibility,
                22,
                onToggleHidden!,
              ),
          ],
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: TextStyle(color: soft, fontSize: 12)),
        ],
      ],
    );
  }

  Widget _iconButton(String tooltip, IconData icon, double size, VoidCallback onTap) => Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(icon, size: size, color: Colors.white.withValues(alpha: 0.85)),
          ),
        ),
      );
}

class _StatItem extends StatelessWidget {
  final StatItemData data;
  final bool hidden;

  const _StatItem({required this.data, required this.hidden});

  @override
  Widget build(BuildContext context) {
    const valueStyle = TextStyle(color: Colors.white, fontSize: 15);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 8,
                backgroundColor: data.color ?? Colors.white.withValues(alpha: 0.2),
                child: Icon(data.icon, size: 10, color: Colors.white),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: hidden
                ? const Text('••••••', style: valueStyle)
                : AnimatedAmount(data.value, withSymbol: false, style: valueStyle),
          ),
        ],
      ),
    );
  }
}
