/// RevenueCat configuration.
///
/// Paste your RevenueCat **Android** SDK key here (RevenueCat dashboard →
/// Project settings → API keys → the Google/Play "public app-specific" key).
/// While this is empty, the app runs in **local-stub mode**: the paywall unlocks
/// plans locally with no real charge, so everything still builds and runs.
/// The moment a real key is set, the app switches to real Google Play purchases.
const String kRevenueCatApiKey = 'goog_QPmORvoQxxYlYbJbarzBjCvAqBs';

/// Entitlement identifiers you create in RevenueCat (Project → Entitlements).
const String kEntitlementPlus = 'plus';
const String kEntitlementPremium = 'premium';

/// Play subscription product IDs — used to match RevenueCat packages to plans.
const String kProductPlus = 'pickmeup_plus_monthly';
const String kProductPremium = 'pickmeup_premium_monthly';

/// True once a real RevenueCat key is present (real billing active).
bool get billingEnabled => kRevenueCatApiKey.isNotEmpty;
