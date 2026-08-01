import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'billing_config.dart';
import 'sounds.dart';

/// The user's subscription tier. Stored locally for now (a stub for real Google
/// Play billing). Only paid tiers may listen while the app is closed.
/// (The `pro` enum value is the "Premium" plan — the internal name is kept for
/// stored-preference stability; the display label is "Premium".)
enum Plan { free, plus, pro }

extension PlanX on Plan {
  String get label => switch (this) {
        Plan.free => 'Free',
        Plan.plus => 'Plus',
        Plan.pro => 'Premium',
      };

  /// Whether this tier may run the background foreground-service (listen while
  /// the app is closed / screen off). Free is foreground-only.
  bool get allowsBackground => this != Plan.free;
}

/// Whether a sound of [tier] may be *used* (set + played) on [plan].
/// Plus sounds are available to everyone; Premium sounds require the Premium
/// (Plan.pro) plan.
bool soundAllowedForPlan(SoundTier tier, Plan plan) => switch (tier) {
      SoundTier.free || SoundTier.plus => true,
      SoundTier.pro => plan == Plan.pro,
    };

/// The tier of a stored sound id. Uploaded sounds (absolute device-file paths)
/// are Premium; otherwise look it up in the catalog (defaults to plus).
SoundTier tierForAsset(String asset) {
  if (asset.startsWith('/')) return SoundTier.pro; // uploaded clip
  for (final p in kAllPresets) {
    if (p.asset == asset) return p.tier;
  }
  return SoundTier.plus;
}

/// Entitlement store. With a RevenueCat key set ([billingEnabled]), the plan is
/// driven by RevenueCat's active entitlements and cached to prefs so the
/// background service isolate (which can't talk to RevenueCat) can read it.
/// Without a key, it falls back to a local stub for development.
class Entitlement {
  static const _key = 'plan';

  /// Configure RevenueCat once at startup. No-op in stub mode.
  static Future<void> init() async {
    if (!billingEnabled) return;
    await Purchases.setLogLevel(LogLevel.error);
    await Purchases.configure(PurchasesConfiguration(kRevenueCatApiKey));
  }

  /// The plan for the UI. In billing mode, resolved from RevenueCat and cached;
  /// in stub mode (or if RevenueCat is unreachable) read from the cache.
  static Future<Plan> current() async {
    if (billingEnabled) {
      try {
        final plan = _planFromInfo(await Purchases.getCustomerInfo());
        await _cache(plan);
        return plan;
      } catch (_) {
        // Offline or not-yet-configured — fall back to the last-known plan.
      }
    }
    return _readCached();
  }

  /// Last-known plan from prefs. Safe to call from the service isolate.
  static Future<Plan> cachedPlan() => _readCached();

  /// Buy a package; returns the resulting plan. (billing mode)
  static Future<Plan> purchase(Package package) async {
    final result = await Purchases.purchase(PurchaseParams.package(package));
    final plan = _planFromInfo(result.customerInfo);
    await _cache(plan);
    return plan;
  }

  /// Restore prior purchases; returns the resulting plan. (billing mode)
  static Future<Plan> restore() async {
    final plan = _planFromInfo(await Purchases.restorePurchases());
    await _cache(plan);
    return plan;
  }

  /// Current RevenueCat offerings (null in stub mode).
  static Future<Offerings?> offerings() async {
    if (!billingEnabled) return null;
    return Purchases.getOfferings();
  }

  /// Stub-mode plan setter (paywall uses this only when billing is disabled).
  static Future<void> setPlan(Plan plan) => _cache(plan);

  static Plan _planFromInfo(CustomerInfo info) {
    final active = info.entitlements.active;
    if (active.containsKey(kEntitlementPremium)) return Plan.pro;
    if (active.containsKey(kEntitlementPlus)) return Plan.plus;
    return Plan.free;
  }

  static Future<Plan> _readCached() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_key);
    return Plan.values.firstWhere((p) => p.name == name, orElse: () => Plan.free);
  }

  static Future<void> _cache(Plan plan) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, plan.name);
  }
}
