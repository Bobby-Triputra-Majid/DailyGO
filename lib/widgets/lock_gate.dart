import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/lock_provider.dart';

// Same colors as the splash screen, which this usually follows.
const Color _bg = Color(0xFF0E5EB3);
const Color _bgDeep = Color(0xFF062F63);
const Color _accent = Color(0xFF6BE675);

/// Center of the fingerprint. Kept in the upper part of the screen because
/// the phone's own fingerprint/PIN prompt covers the lower part.
const Alignment _printSpot = Alignment(0, -0.42);

/// Covers the whole app, dialogs included, while [LockProvider.locked].
/// Whatever was open stays as it was underneath. Once unlocked, the cover
/// shows a check mark and opens up through a growing circle.
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final LockProvider _lock = context.read<LockProvider>();
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late bool _locked = _lock.locked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock.addListener(_onLockChanged);
    _exit.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) setState(() {});
    });
  }

  void _onLockChanged() {
    if (_lock.locked == _locked) return;
    setState(() => _locked = _lock.locked);
    if (_locked) {
      _exit.value = 0;
    } else if (MediaQuery.of(context).disableAnimations) {
      _exit.value = 1;
    } else {
      _exit.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _lock.removeListener(_onLockChanged);
    WidgetsBinding.instance.removeObserver(this);
    _exit.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _lock.onLeave(DateTime.now());
    if (state == AppLifecycleState.resumed) _lock.onReturn(DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final covered = _locked || _exit.isAnimating;
    return Stack(
      children: [
        Offstage(offstage: _locked, child: widget.child),
        if (covered)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_locked,
              child: ClipPath(
                clipper: _HoleClipper(CurvedAnimation(parent: _exit, curve: const Interval(0.5, 1, curve: Curves.easeInCubic))),
                child: _LockView(exit: _exit),
              ),
            ),
          ),
      ],
    );
  }
}

class _LockView extends StatefulWidget {
  final Animation<double> exit;
  const _LockView({required this.exit});

  @override
  State<_LockView> createState() => _LockViewState();
}

class _LockViewState extends State<_LockView> with TickerProviderStateMixin {
  late final LockProvider _lock = context.read<LockProvider>();
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  late final AnimationController _scan = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );
  late final Animation<double> _check = CurvedAnimation(
    parent: widget.exit,
    curve: const Interval(0, 0.32, curve: Curves.easeOutBack),
  );
  late int _failures = _lock.failures;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _lock.addListener(_onLockChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.of(context).disableAnimations) _enter.value = 1;
    _start();
  }

  Future<void> _start() async {
    // Let the fingerprint appear before the phone's prompt slides over.
    if (_enter.value < 1) await _enter.forward().orCancel.catchError((_) {});
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _lock.unlock();
  }

  void _onLockChanged() {
    final animate = !MediaQuery.of(context).disableAnimations;
    if (_lock.asking && animate) {
      if (!_scan.isAnimating) _scan.repeat();
    } else {
      _scan.stop();
      _scan.value = 0;
    }
    if (_lock.failures != _failures) {
      _failures = _lock.failures;
      if (animate) _shake.forward(from: 0);
    }
    setState(() {});
  }

  @override
  void dispose() {
    _lock.removeListener(_onLockChanged);
    _enter.dispose();
    _scan.dispose();
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _lock.locked && !_lock.asking && _enter.isCompleted;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_bg, _bgDeep],
            ),
          ),
          child: Stack(
            children: [
              Align(
                alignment: _printSpot,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_enter, _scan, _shake, widget.exit]),
                  builder: (_, _) => _fingerprint(),
                ),
              ),
              Align(
                alignment: const Alignment(0, 0.02),
                child: FadeTransition(
                  opacity: _enter,
                  child: const Text(
                    'DailyGO',
                    style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              if (waiting)
                Align(
                  alignment: const Alignment(0, 0.72),
                  child: FilledButton.icon(
                    onPressed: _lock.unlock,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: _bg,
                      minimumSize: const Size(160, 48),
                    ),
                    icon: const Icon(Icons.lock_open),
                    label: const Text('Buka'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fingerprint() {
    final shake = math.sin(_shake.value * math.pi * 6) * 12 * (1 - _shake.value);
    final enter = Curves.easeOutBack.transform(_enter.value);
    final done = _check.value.clamp(0.0, 1.0);
    return Opacity(
      opacity: _enter.value,
      child: Transform.translate(
        offset: Offset(shake, 0),
        child: Transform.scale(
          scale: 0.6 + 0.4 * enter,
          child: SizedBox.square(
            dimension: 220,
            child: CustomPaint(
              painter: _ScanPainter(
                scan: _scan.isAnimating ? _scan.value : null,
                done: done,
                failed: _shake.isAnimating,
              ),
              child: Center(
                child: done > 0
                    ? Transform.scale(
                        scale: _check.value,
                        child: const Icon(Icons.check_rounded, size: 88, color: _bgDeep),
                      )
                    : ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: _printShader,
                        child: const Icon(Icons.fingerprint, size: 104, color: Colors.white),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// White at rest; while scanning, a green band follows the scan line.
  Shader _printShader(Rect rect) {
    if (!_scan.isAnimating) {
      return const LinearGradient(colors: [Colors.white, Colors.white]).createShader(rect);
    }
    final y = _sweep(_scan.value);
    final faded = Colors.white.withValues(alpha: 0.45);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [faded, _accent, faded],
      stops: [(y - 0.35).clamp(0.0, 1.0), y, (y + 0.35).clamp(0.0, 1.0)],
    ).createShader(rect);
  }
}

/// Down and back up, slowing at both ends.
double _sweep(double t) => (1 - math.cos(t * 2 * math.pi)) / 2;

class _ScanPainter extends CustomPainter {
  /// Progress of the scan loop, or null when not scanning.
  final double? scan;
  final double done;
  final bool failed;
  const _ScanPainter({required this.scan, required this.done, required this.failed});

  static const double _radius = 80;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, _radius, Paint()..color = Colors.white.withValues(alpha: 0.10));
    canvas.drawCircle(
      center,
      _radius,
      stroke
        ..strokeWidth = 2
        ..color = failed ? const Color(0xFFFF8A80) : Colors.white.withValues(alpha: 0.35),
    );

    final t = scan;
    if (t != null) {
      for (final delay in const [0.0, 0.5]) {
        final p = (t + delay) % 1;
        canvas.drawCircle(
          center,
          _radius + 30 * p,
          stroke
            ..strokeWidth = 2
            ..color = _accent.withValues(alpha: 0.5 * (1 - p)),
        );
      }
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: _radius),
        t * 2 * math.pi - math.pi / 2,
        math.pi * 0.6,
        false,
        stroke
          ..strokeWidth = 4
          ..color = _accent,
      );
      final y = center.dy - 52 + 104 * _sweep(t);
      final line = Rect.fromCenter(center: Offset(center.dx, y), width: 116, height: 3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(line.inflate(4), const Radius.circular(6)),
        Paint()..color = _accent.withValues(alpha: 0.25),
      );
      canvas.drawRRect(RRect.fromRectAndRadius(line, const Radius.circular(2)), Paint()..color = _accent);
    }

    if (done > 0) canvas.drawCircle(center, _radius * done, Paint()..color = _accent);
  }

  @override
  bool shouldRepaint(_ScanPainter old) => old.scan != scan || old.done != done || old.failed != failed;
}

/// Everything except a circle growing out of the fingerprint.
class _HoleClipper extends CustomClipper<Path> {
  final Animation<double> progress;
  _HoleClipper(this.progress) : super(reclip: progress);

  @override
  Path getClip(Size size) {
    final screen = Path()..addRect(Offset.zero & size);
    if (progress.value <= 0) return screen;
    final radius = size.longestSide * 1.1 * progress.value;
    final hole = Path()..addOval(Rect.fromCircle(center: _printSpot.alongSize(size), radius: radius));
    return Path.combine(PathOperation.difference, screen, hole);
  }

  @override
  bool shouldReclip(_HoleClipper old) => old.progress != progress;
}
