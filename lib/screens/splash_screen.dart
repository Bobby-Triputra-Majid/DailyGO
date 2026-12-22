import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../providers/lock_provider.dart';
import 'root_shell.dart';

// Same blue as the native launch screen, so there's no color jump when
// Flutter takes over.
const Color _bg = Color(0xFF0E5EB3);
const Color _bgDeep = Color(0xFF062F63);
const Color _line = Color(0xFF6BE675);

/// Shown once at cold start: a chart line climbs across the screen, the
/// logo springs in with a pulse, the name appears letter by letter, then
/// the app opens through a growing circle.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  static const _name = 'DailyGO';

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );
  bool _started = false;

  late final _chart = _part(0.0, 0.72, Curves.easeInOutSine);
  late final _logoFade = _part(0.30, 0.42, Curves.easeOut);
  late final _logoScale = _part(0.30, 0.55, Curves.easeOutBack);
  late final _pulse = _part(0.44, 0.85, Curves.easeOutCubic);
  late final _tagline = _part(0.76, 0.92, Curves.easeOut);
  late final _letters = [
    for (var i = 0; i < _name.length; i++) _part(0.52 + i * 0.03, 0.64 + i * 0.03, Curves.easeOutBack),
  ];

  Animation<double> _part(double from, double to, Curve curve) => CurvedAnimation(
    parent: _controller,
    curve: Interval(from, to, curve: curve),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Respect the phone's "remove animations" setting.
    if (MediaQuery.of(context).disableAnimations) _controller.value = 1;
    _run();
  }

  Future<void> _run() async {
    if (_controller.value < 1) await _controller.forward().orCancel.catchError((_) {});
    await Future.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;
    context.read<LockProvider>().lockIfEnabled();
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 550),
        pageBuilder: (_, _, _) => const RootShell(),
        transitionsBuilder: (_, animation, _, child) => AnimatedBuilder(
          animation: animation,
          builder: (_, child) => ClipPath(
            clipBehavior: animation.isCompleted ? Clip.none : Clip.antiAlias,
            clipper: _CircleReveal(Curves.easeInOutCubic.transform(animation.value)),
            child: child,
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _bg,
        body: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [_bg, Color.lerp(_bg, _bgDeep, _chart.value)!],
                  ),
                ),
              ),
              CustomPaint(painter: _ChartPainter(_chart.value)),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      painter: _PulsePainter(_pulse.value),
                      child: Opacity(
                        opacity: _logoFade.value,
                        child: Transform.scale(
                          scale: 0.3 + 0.7 * _logoScale.value,
                          child: Image.asset('assets/images/app_icon_source.png', width: 148, height: 148),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < _name.length; i++)
                          Opacity(
                            opacity: _letters[i].value.clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset(0, 24 * (1 - _letters[i].value)),
                              child: Text(
                                _name[i],
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Opacity(
                      opacity: _tagline.value * 0.85,
                      child: const Text(
                        'Jadwal Teratur, Ongkos Terukur',
                        style: TextStyle(color: Colors.white, fontSize: 13, letterSpacing: 0.3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rising chart line, drawn from bottom-left to top-right with a glowing
/// tip and a soft fill underneath.
class _ChartPainter extends CustomPainter {
  final double progress;
  const _ChartPainter(this.progress);

  static const _points = [
    Offset(-0.02, 0.90),
    Offset(0.18, 0.76),
    Offset(0.32, 0.82),
    Offset(0.52, 0.68),
    Offset(0.72, 0.75),
    Offset(0.90, 0.46),
    Offset(1.04, 0.14),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final path = Path();
    for (var i = 0; i < _points.length; i++) {
      final x = _points[i].dx * size.width;
      final y = _points[i].dy * size.height;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final metric = path.computeMetrics().first;
    final end = metric.length * progress;
    final drawn = metric.extractPath(0, end);
    final tip = metric.getTangentForOffset(end)!.position;

    final fill = Path.from(drawn)
      ..lineTo(tip.dx, size.height)
      ..lineTo(_points.first.dx * size.width, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_line.withValues(alpha: 0.20), _line.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      drawn,
      stroke
        ..strokeWidth = 12
        ..color = _line.withValues(alpha: 0.18),
    );
    canvas.drawPath(
      drawn,
      stroke
        ..strokeWidth = 3.5
        ..color = _line.withValues(alpha: 0.75),
    );
    canvas.drawCircle(tip, 14, Paint()..color = _line.withValues(alpha: 0.25));
    canvas.drawCircle(tip, 5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.progress != progress;
}

/// Two rings spreading out from behind the logo.
class _PulsePainter extends CustomPainter {
  final double progress;
  const _PulsePainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    for (final delay in const [0.0, 0.25]) {
      final t = ((progress - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (t <= 0 || t >= 1) continue;
      canvas.drawCircle(
        size.center(Offset.zero),
        size.width * (0.42 + 0.75 * t),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - t) + 0.5
          ..color = Colors.white.withValues(alpha: 0.5 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.progress != progress;
}

class _CircleReveal extends CustomClipper<Path> {
  final double progress;
  const _CircleReveal(this.progress);

  @override
  Path getClip(Size size) {
    final radius = math.sqrt(size.width * size.width + size.height * size.height) / 2;
    return Path()..addOval(Rect.fromCircle(center: size.center(Offset.zero), radius: radius * progress));
  }

  @override
  bool shouldReclip(_CircleReveal old) => old.progress != progress;
}
