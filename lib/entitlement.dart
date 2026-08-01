import 'package:shared_preferences/shared_preferences.dart';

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

/// Local entitlement store. Replace [setPlan] with a real Play Billing purchase
/// callback when billing is wired up; the rest of the app reads [current].
class Entitlement {
  static const _key = 'plan';

  static Future<Plan> current() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_key);
    return Plan.values.firstWhere(
      (p) => p.name == name,
      orElse: () => Plan.free,
    );
  }

  static Future<void> setPlan(Plan plan) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, plan.name);
  }
}
