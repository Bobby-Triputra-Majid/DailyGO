import 'package:flutter/material.dart';
import '../utils/currency_formatter.dart';

/// Shared motion, so everything moves at the same pace.
const kMotion = Duration(milliseconds: 260);
const kMotionCurve = Curves.easeOutCubic;

/// An amount that counts to its new value when it changes. The first value
/// shows right away.
class AnimatedAmount extends StatelessWidget {
  final double value;
  final bool withSymbol;
  final TextStyle? style;

  /// Overrides how each step is written out.
  final String Function(double value)? format;

  const AnimatedAmount(this.value, {super.key, this.withSymbol = true, this.style, this.format});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: value, end: value),
        duration: const Duration(milliseconds: 420),
        curve: kMotionCurve,
        builder: (_, v, _) => Text(
          format?.call(v) ?? formatRupiah(v, withSymbol: withSymbol),
          maxLines: 1,
          style: style,
        ),
      );
}

/// Cross-fades to the new [child] whenever [id] changes, and eases the
/// height to fit it.
class SmoothSwap extends StatelessWidget {
  final Object id;
  final Widget child;

  const SmoothSwap({super.key, required this.id, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: kMotion,
        curve: kMotionCurve,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: kMotion,
          switchInCurve: kMotionCurve,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            fit: StackFit.passthrough,
            children: [...previous, ?current],
          ),
          child: KeyedSubtree(key: ValueKey(id), child: child),
        ),
      );
}

/// Fades and lifts [child] into place, a little later for each [index].
class StaggerIn extends StatelessWidget {
  final int index;
  final Widget child;

  const StaggerIn({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    // Capped so a long list doesn't keep trickling in.
    final delay = 45 * index.clamp(0, 8);
    final total = delay + 320;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: kMotionCurve),
      builder: (_, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: child),
      ),
      child: child,
    );
  }
}

/// One bar split by share of the total, unrolling from the left.
class SplitBar extends StatelessWidget {
  final List<(double share, Color color)> parts;

  const SplitBar({super.key, required this.parts});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 600),
        curve: kMotionCurve,
        builder: (_, v, child) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Align(alignment: Alignment.centerLeft, widthFactor: v, child: child),
        ),
        child: SizedBox(
          height: 16,
          child: Row(
            children: [
              for (final (i, (share, color)) in parts.indexed)
                Expanded(
                  // At least a sliver, so tiny ones can still be seen.
                  flex: (share * 1000).round().clamp(6, 1000),
                  child: Container(margin: EdgeInsets.only(left: i == 0 ? 0 : 2), color: color),
                ),
            ],
          ),
        ),
      );
}

/// Rounded bar filled up to [share] (0-1); grows into place.
class GrowBar extends StatelessWidget {
  final double share;
  final Color color;

  const GrowBar({super.key, required this.share, required this.color});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: share),
        duration: const Duration(milliseconds: 520),
        curve: kMotionCurve,
        builder: (_, v, _) => LinearProgressIndicator(
          value: v,
          minHeight: 5,
          color: color,
          backgroundColor: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
      );
}

/// Page change: the new page slides in from the right while fading in, and
/// the old one drifts a little to the left. Going back plays it in reverse.
class SmoothPageTransitions extends PageTransitionsBuilder {
  const SmoothPageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 360);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enter = animation.drive(CurveTween(curve: kMotionCurve));
    final leave = secondaryAnimation.drive(CurveTween(curve: kMotionCurve));
    return SlideTransition(
      position: leave.drive(Tween(begin: Offset.zero, end: const Offset(-0.12, 0))),
      child: SlideTransition(
        position: enter.drive(Tween(begin: const Offset(0.35, 0), end: Offset.zero)),
        child: FadeTransition(opacity: enter, child: child),
      ),
    );
  }
}

/// Opens up when it first appears, and folds away once [visible] is false.
class Collapsible extends StatefulWidget {
  final bool visible;

  /// Fully open.
  final VoidCallback? onShown;

  /// Fully folded, so it can be taken out of the list.
  final VoidCallback onHidden;
  final Widget child;

  const Collapsible({super.key, this.visible = true, this.onShown, required this.onHidden, required this.child});

  @override
  State<Collapsible> createState() => _CollapsibleState();
}

class _CollapsibleState extends State<Collapsible> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: kMotion)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onShown?.call();
      if (status == AnimationStatus.dismissed) widget.onHidden();
    })
    ..forward();
  late final _curve = CurvedAnimation(parent: _anim, curve: kMotionCurve, reverseCurve: Curves.easeInCubic);

  @override
  void didUpdateWidget(Collapsible old) {
    super.didUpdateWidget(old);
    if (old.visible != widget.visible) widget.visible ? _anim.forward() : _anim.reverse();
  }

  @override
  void dispose() {
    _curve.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !widget.visible,
        child: SizeTransition(
          sizeFactor: _curve,
          alignment: Alignment.topCenter,
          child: FadeTransition(opacity: _curve, child: widget.child),
        ),
      );
}

/// Shrinks [child] a touch while it's held down.
class PressScale extends StatefulWidget {
  final Widget child;

  const PressScale({super.key, required this.child});

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down ? 0.95 : 1,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

/// Briefly tints a row that was only just recorded, so it's easy to spot
/// after saving. [id] is a transaction or group id, which starts with the
/// time it was made in microseconds.
class NewRowFlash extends StatefulWidget {
  final String id;
  final Widget child;

  const NewRowFlash({super.key, required this.id, required this.child});

  static bool _isFresh(String id) {
    final made = int.tryParse(id.split('_').first);
    if (made == null) return false;
    final age = DateTime.now().microsecondsSinceEpoch - made;
    return age >= 0 && age < const Duration(seconds: 4).inMicroseconds;
  }

  @override
  State<NewRowFlash> createState() => _NewRowFlashState();
}

class _NewRowFlashState extends State<NewRowFlash> {
  // Decided once: the list is already rebuilt while the form is closing.
  late final bool _fresh = NewRowFlash._isFresh(widget.id);

  @override
  Widget build(BuildContext context) => !_fresh
      ? widget.child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: 0),
          duration: const Duration(milliseconds: 1600),
          curve: Curves.easeInCubic,
          builder: (_, v, child) => DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.2 * v)),
            child: child,
          ),
          child: widget.child,
        );
}

/// A tick that pops up for a moment. Floats above everything and doesn't
/// block taps, so the form can close right away.
void showSavedMark(OverlayState overlay) {
  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => _SavedMark(onDone: () => entry.remove()));
  overlay.insert(entry);
}

class _SavedMark extends StatefulWidget {
  final VoidCallback onDone;

  const _SavedMark({required this.onDone});

  @override
  State<_SavedMark> createState() => _SavedMarkState();
}

class _SavedMarkState extends State<_SavedMark> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  late final _opacity = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 15),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 60),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 25),
  ]).animate(_anim);
  late final _scale = _anim.drive(
    Tween(begin: 0.6, end: 1.0).chain(CurveTween(curve: const Interval(0, 0.35, curve: Curves.easeOutBack))),
  );

  @override
  void initState() {
    super.initState();
    _anim.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Center(
          child: FadeTransition(
            opacity: _opacity,
            child: ScaleTransition(
              scale: _scale,
              child: Semantics(
                label: 'Tersimpan',
                liveRegion: true,
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.green.shade600),
                  child: const Icon(Icons.check_rounded, size: 44, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      );
}
