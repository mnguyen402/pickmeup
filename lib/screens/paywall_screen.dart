import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../billing_config.dart';
import '../entitlement.dart';
import '../theme.dart';
import '../widgets/pulse_ring.dart';

/// Opens the plans / paywall screen. [current] is the user's active plan.
Future<void> showPaywall(BuildContext context, {required Plan current}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
        builder: (_) => PaywallScreen(current: current), fullscreenDialog: true),
  );
}

class _Plan {
  const _Plan(this.name, this.badge, this.price, this.unit, this.subtitle,
      this.features, this.highlight);
  final String name;
  final String? badge;
  final String price;
  final String? unit;
  final String subtitle;
  final List<String> features;
  final bool highlight;
}

const _plans = [
  _Plan('Free', null, '\$0', null, 'Only while the app is open', [], false),
  _Plan('Plus', null, '\$6.67', 'per month', 'Presets, unlocked everywhere', [
    'Plays with the app closed, screen off',
    'Every free preset, both events',
  ], false),
  _Plan('Premium', 'POPULAR', '\$12.67', 'per month',
      'Everything in Plus — and the one most people want', [
    'Every sound in the app',
    'Upload your own clips',
    'Several sounds per event, played at random',
  ], true),
];

/// Plan enum for each card index.
const _planFor = [Plan.free, Plan.plus, Plan.pro];

class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key, required this.current});

  final Plan current;

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  late int _selected =
      widget.current == Plan.free ? 2 : _planFor.indexOf(widget.current);
  final Map<Plan, Package> _packages = {};
  final Map<Plan, String> _prices = {}; // live Play prices, e.g. "$4.99"
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (billingEnabled) _loadOfferings();
  }

  Future<void> _loadOfferings() async {
    try {
      final offerings = await Entitlement.offerings();
      final pkgs = offerings?.current?.availablePackages ?? const [];
      if (!mounted) return;
      setState(() {
        for (final p in pkgs) {
          final id = p.storeProduct.identifier;
          if (id.startsWith(kProductPremium)) {
            _packages[Plan.pro] = p;
            _prices[Plan.pro] = p.storeProduct.priceString;
          } else if (id.startsWith(kProductPlus)) {
            _packages[Plan.plus] = p;
            _prices[Plan.plus] = p.storeProduct.priceString;
          }
        }
      });
    } catch (_) {/* leave static prices */}
  }

  /// Live Play price for a plan, else the placeholder from [_plans].
  String _priceFor(Plan plan, String fallback) => _prices[plan] ?? fallback;

  void _snack(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// Act on the selected plan: real purchase in billing mode, stub otherwise.
  Future<void> _act(Plan planEnum) async {
    if (planEnum == Plan.free) {
      if (billingEnabled) {
        _snack('Manage or cancel your subscription in Google Play.');
      } else {
        await Entitlement.setPlan(Plan.free);
        if (mounted) Navigator.pop(context);
      }
      return;
    }
    if (!billingEnabled) {
      await Entitlement.setPlan(planEnum); // stub unlock
      if (mounted) Navigator.pop(context);
      return;
    }
    final pkg = _packages[planEnum];
    if (pkg == null) {
      _snack('That plan isn’t available right now.');
      return;
    }
    setState(() => _busy = true);
    try {
      await Entitlement.purchase(pkg);
      if (mounted) Navigator.pop(context);
    } on PlatformException catch (e) {
      if (PurchasesErrorHelper.getErrorCode(e) !=
          PurchasesErrorCode.purchaseCancelledError) {
        _snack('Purchase didn’t go through. Please try again.');
      }
    } catch (_) {
      _snack('Purchase didn’t go through. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (!billingEnabled) {
      _snack('Restore works once billing is set up.');
      return;
    }
    setState(() => _busy = true);
    try {
      final plan = await Entitlement.restore();
      if (!mounted) return;
      if (plan == Plan.free) {
        _snack('No active purchases found.');
      } else {
        _snack('${plan.label} restored.');
        Navigator.pop(context);
      }
    } catch (_) {
      _snack('Couldn’t restore purchases.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plans[_selected];
    return Scaffold(
      backgroundColor: AppColors.bgBottom,
      body: AppBackground(
        glowAlign: const Alignment(0, -0.75),
        glowIntensity: 0.6,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 24, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_rounded,
                          color: AppColors.cream),
                      tooltip: 'Back',
                    ),
                    const Spacer(),
                    const Text('Plans', style: AppText.navAction),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  children: [
                    const SizedBox(height: 8),
                    const Center(
                      child: PulseRing(size: 150, icon: Icons.check_rounded),
                    ),
                    const SizedBox(height: 24),
                    const Text('You heard it.', style: AppText.display),
                    const SizedBox(height: 12),
                    const Text(
                      'Two sounds, free, forever — but the listening stops the '
                      'moment you close the app.',
                      style: AppText.body,
                    ),
                    const SizedBox(height: 24),
                    for (var i = 0; i < _plans.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _planCard(
                            _plans[i],
                            i == _selected,
                            _planFor[i] == widget.current,
                            _priceFor(_planFor[i], _plans[i].price),
                            () => setState(() => _selected = i)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                child: _cta(plan),
              ),
              TextButton(
                onPressed: _busy ? null : _restore,
                child: const Text('Restore purchases',
                    style: TextStyle(color: AppColors.muted, fontSize: 13)),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  'Billed monthly through Google Play · cancel anytime',
                  textAlign: TextAlign.center,
                  style: AppText.footer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cta(_Plan plan) {
    final planEnum = _planFor[_selected];
    final isCurrent = planEnum == widget.current;
    final price = _priceFor(planEnum, plan.price);
    final label = _busy
        ? 'Please wait…'
        : isCurrent
            ? 'You’re on ${plan.name}'
            : planEnum == Plan.free
                ? (billingEnabled ? 'Manage in Google Play' : 'Switch to Free')
                : 'Start ${plan.name} — $price a month';
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: (isCurrent || _busy) ? null : () => _act(planEnum),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          disabledBackgroundColor: AppColors.cardFill,
          padding: const EdgeInsets.symmetric(vertical: 18),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: Text(
          label,
          style: const TextStyle(
              fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
        ),
      ),
    );
  }

  Widget _planCard(_Plan plan, bool selected, bool isCurrent, String price,
      VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: plan.highlight
              ? AppColors.accent.withValues(alpha: 0.08)
              : AppColors.cardFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.cardBorder,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: selected ? AppColors.accent : AppColors.faint,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(plan.name,
                              style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.cream)),
                          if (isCurrent)
                            _badge('CURRENT')
                          else if (plan.badge != null)
                            _badge(plan.badge!),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(plan.subtitle, style: AppText.rowSub),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(price,
                        style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: AppColors.cream)),
                    if (plan.unit != null)
                      Text(plan.unit!,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ],
            ),
            if (plan.features.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (final f in plan.features)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.check_rounded,
                          color: AppColors.accent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(f,
                              style: const TextStyle(
                                  fontSize: 15, color: AppColors.cream))),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _badge(String text) {
    final isPopular = text == 'POPULAR';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isPopular ? AppColors.accent : AppColors.cardBorder,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: isPopular ? Colors.white : AppColors.muted)),
    );
  }
}
