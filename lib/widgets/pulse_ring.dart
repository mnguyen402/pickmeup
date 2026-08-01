import 'package:flutter/material.dart';

import '../theme.dart';

/// The concentric-ring glowing orb used across every screen.
///
/// When [live] is true the rings breathe gently to signal it's listening.
class PulseRing extends StatefulWidget {
  const PulseRing({
    super.key,
    this.size = 260,
    this.icon = Icons.arrow_upward_rounded,
    this.live = false,
    this.onTap,
  });

  final double size;
  final IconData icon;
  final bool live;
  final VoidCallback? onTap;

  @override
  State<PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<PulseRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final core = widget.size * 0.42;
    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = widget.live ? _c.value : 0.0;
            return Stack(
              alignment: Alignment.center,
              children: [
                _ring(widget.size, 0.06 + 0.05 * (1 - t)),
                _ring(widget.size * 0.72, 0.10 + 0.06 * (1 - t)),
                // Glowing core.
                Container(
                  width: core * (1 + 0.03 * t),
                  height: core * (1 + 0.03 * t),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: [AppColors.accentBright, AppColors.accent],
                      stops: [0.0, 1.0],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.glow
                            .withValues(alpha: widget.live ? 0.55 : 0.4),
                        blurRadius: 40 + 20 * t,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Icon(widget.icon, color: Colors.white, size: core * 0.4),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _ring(double d, double alpha) => Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: alpha),
            width: 1,
          ),
        ),
      );
}
