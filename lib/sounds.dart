import 'dart:convert';

import 'sounds_library.dart';

export 'sounds_library.dart';

/// Encode/decode a per-event sound selection (a list of sound ids) for prefs.
String encodeSoundList(List<String> list) => jsonEncode(list);

List<String> decodeSoundList(String? json) {
  if (json == null) return const [];
  try {
    final v = jsonDecode(json);
    if (v is List) return v.whereType<String>().toList();
  } catch (_) {}
  return const [];
}

/// Which plan a sound belongs to. Gating is presentational for now — there is
/// no entitlement state in the app yet — but the tier drives how the picker
/// groups and locks each row.
enum SoundTier { free, plus, pro }

/// A selectable sound. [asset] is the path under assets/ (no leading "assets/").
class SoundPreset {
  const SoundPreset(this.name, this.description, this.asset,
      {this.tier = SoundTier.free});
  final String name;
  final String description;
  final String asset;
  final SoundTier tier;

  bool get premium => tier != SoundTier.free;
}

/// Every shipped sound, in picker order: two categories only — the Plus library
/// (25 clips) and the Premium library (26 clips).
const List<SoundPreset> kAllPresets = [
  ...kPlusLibrary,
  ...kProLibrary,
];

/// Default event sounds (first clip of each event, drawn from the Plus library).
const String kDefaultPickupSound = 'sounds/plus_01.m4a';
const String kDefaultPutdownSound = 'sounds/plus_02.m4a';

/// Sentinel meaning "play nothing for this event". Stored as an empty string.
const String kNoSound = '';

final Map<String, String> _nameByAsset = {
  for (final p in kAllPresets) p.asset: p.name,
};

/// Whether an asset path is a valid choice — a catalog sound, or "No sound".
bool isKnownAsset(String asset) =>
    asset == kNoSound || _nameByAsset.containsKey(asset);

/// Return [stored] if it's still a valid choice, otherwise [fallback].
/// Protects against a preference left behind by a since-removed sound.
String validAssetOr(String stored, String fallback) =>
    isKnownAsset(stored) ? stored : fallback;

/// Display name for a stored sound id. "No sound" shows as "Off"; uploaded
/// clips (device-file paths) show as "Uploaded".
String soundNameForAsset(String asset) {
  if (asset == kNoSound) return 'Off';
  if (asset.startsWith('/')) return 'Uploaded';
  return _nameByAsset[asset] ?? 'Custom';
}
