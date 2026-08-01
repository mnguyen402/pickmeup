import 'package:flutter/material.dart';

/// PickMeUp design system — deep maroon glow, cream italic display type.
class AppColors {
  static const bgTop = Color(0xFF2E0D13);
  static const bgMid = Color(0xFF1A080C);
  static const bgBottom = Color(0xFF080405);
  static const glow = Color(0xFFE5484D);
  static const accent = Color(0xFFDE3B43);
  static const accentBright = Color(0xFFF15A60);
  static const cream = Color(0xFFF7EEE9);
  static const muted = Color(0xFF9A8A88);
  static const faint = Color(0xFF6E5F5F);
  static const cardFill = Color(0x0FFFFFFF);
  static const cardBorder = Color(0x1AFFFFFF);
}

class AppText {
  static const display = TextStyle(
    fontSize: 40,
    height: 1.02,
    fontWeight: FontWeight.w800,
    fontStyle: FontStyle.italic,
    color: AppColors.cream,
    letterSpacing: -0.8,
  );
  static const displaySmall = TextStyle(
    fontSize: 34,
    height: 1.02,
    fontWeight: FontWeight.w800,
    fontStyle: FontStyle.italic,
    color: AppColors.cream,
    letterSpacing: -0.6,
  );
  static const body = TextStyle(
    fontSize: 17,
    height: 1.35,
    color: AppColors.muted,
    fontWeight: FontWeight.w400,
  );
  static const brand = TextStyle(
    fontSize: 13,
    letterSpacing: 3.5,
    fontWeight: FontWeight.w700,
    color: AppColors.cream,
  );
  static const navAction = TextStyle(
    fontSize: 15,
    color: AppColors.muted,
    fontWeight: FontWeight.w500,
  );
  static const footer = TextStyle(
    fontSize: 13,
    color: AppColors.faint,
    fontWeight: FontWeight.w400,
  );
  static const sheetTitle = TextStyle(
    fontSize: 26,
    fontWeight: FontWeight.w700,
    color: AppColors.cream,
    letterSpacing: -0.3,
  );
  static const sectionLabel = TextStyle(
    fontSize: 12,
    letterSpacing: 2,
    fontWeight: FontWeight.w700,
    color: AppColors.muted,
  );
  static const rowTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppColors.cream,
  );
  static const rowSub = TextStyle(
    fontSize: 14,
    color: AppColors.muted,
    height: 1.2,
  );
}

/// The small red "PRO" badge.
class ProPill extends StatelessWidget {
  const ProPill({super.key, this.label = 'PRO'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Full-bleed maroon→black background with a radial red glow.
class AppBackground extends StatelessWidget {
  const AppBackground({
    super.key,
    required this.child,
    this.glowAlign = const Alignment(0, -0.35),
    this.glowIntensity = 0.5,
  });

  final Widget child;
  final Alignment glowAlign;
  final double glowIntensity;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.bgTop, AppColors.bgMid, AppColors.bgBottom],
          stops: [0.0, 0.5, 1.0],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: glowAlign,
                  radius: 0.9,
                  colors: [
                    AppColors.glow.withValues(alpha: 0.28 * glowIntensity),
                    AppColors.glow.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// The `● PICKMEUP … action` top bar shared by every screen.
class BrandBar extends StatelessWidget {
  const BrandBar({
    super.key,
    this.actionLabel,
    this.onAction,
    this.live = false,
    this.emphasized = false,
  });

  final String? actionLabel;
  final VoidCallback? onAction;
  final bool live;

  /// Render the action as a filled accent pill instead of plain muted text.
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 12, 0),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: live ? const Color(0xFF57D07A) : AppColors.accent,
              boxShadow: [
                BoxShadow(
                  color: (live ? const Color(0xFF57D07A) : AppColors.accent)
                      .withValues(alpha: 0.7),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          const Text('PICKMEUP', style: AppText.brand),
          const Spacer(),
          if (actionLabel != null)
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: emphasized
                  ? Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.glow.withValues(alpha: 0.35),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Text(actionLabel!,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700)),
                    )
                  : Text(actionLabel!, style: AppText.navAction),
            ),
        ],
      ),
    );
  }
}
