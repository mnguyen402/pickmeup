import 'dart:math';

import 'package:audioplayers/audioplayers.dart';

/// A sound id is either a bundled asset path ("sounds/…") or, for uploads, an
/// absolute device-file path ("/data/…"). This tells them apart.
bool isDeviceFile(String id) => id.startsWith('/');

/// The audioplayers [Source] for a sound id (asset vs uploaded file).
Source sourceFor(String id) =>
    isDeviceFile(id) ? DeviceFileSource(id) : AssetSource(id);

final Random _rand = Random();

/// Pick a random sound id from [ids], or null if the list is empty.
/// With one entry it always returns that one; with several it varies.
String? pickRandomSound(List<String> ids) =>
    ids.isEmpty ? null : ids[_rand.nextInt(ids.length)];
