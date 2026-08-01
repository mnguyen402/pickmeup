import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A user-uploaded sound clip stored in the app's private files.
class UploadedSound {
  const UploadedSound({required this.path, required this.name});
  final String path; // absolute device-file path (also used as the sound id)
  final String name;

  Map<String, String> toJson() => {'path': path, 'name': name};
  static UploadedSound fromJson(Map j) =>
      UploadedSound(path: j['path'] as String, name: j['name'] as String);
}

/// Raised when an uploaded file is rejected; [message] is user-facing.
class UploadException implements Exception {
  const UploadException(this.message);
  final String message;
}

/// Max length for an uploaded clip.
const Duration _kMaxClip = Duration(seconds: 5);

/// File extensions the picker accepts (audio + video, no images).
const List<String> kUploadExtensions = [
  'mp3', 'm4a', 'aac', 'wav', 'ogg', 'opus', 'flac', // audio
  'mp4', 'm4v', 'mov', '3gp', 'webm', 'mkv', // video (audio track extracted)
];

class Uploads {
  static const _key = 'uploads';

  static Future<List<UploadedSound>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map(UploadedSound.fromJson)
            // Drop entries whose file no longer exists.
            .where((s) => File(s.path).existsSync())
            .toList();
      }
    } catch (_) {}
    return [];
  }

  /// Validate [srcPath] (must contain audio and be under 5s), copy it into the
  /// app's storage, and record it. Throws [UploadException] on rejection.
  static Future<UploadedSound> add(String srcPath, String originalName) async {
    final duration = await _probeDuration(srcPath);
    if (duration == null || duration == Duration.zero) {
      throw const UploadException(
          'No audio found in that file — pick an audio or video clip.');
    }
    if (duration > _kMaxClip) {
      throw const UploadException('Clip must be under 5 seconds.');
    }

    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/uploads');
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = srcPath.contains('.') ? srcPath.split('.').last : 'm4a';
    final dest = '${dir.path}/up_${_stamp()}.$ext';
    await File(srcPath).copy(dest);

    final sound = UploadedSound(path: dest, name: _cleanName(originalName));
    final all = await list()
      ..add(sound);
    await _save(all);
    return sound;
  }

  static Future<void> remove(String path) async {
    final all = await list()..removeWhere((s) => s.path == path);
    await _save(all);
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  static Future<void> _save(List<UploadedSound> sounds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(sounds.map((s) => s.toJson()).toList()));
  }

  /// Read a clip's duration by loading it; null if it has no playable audio.
  static Future<Duration?> _probeDuration(String path) async {
    final player = AudioPlayer();
    final completer = Completer<Duration>();
    final sub = player.onDurationChanged.listen((d) {
      if (!completer.isCompleted && d > Duration.zero) completer.complete(d);
    });
    try {
      await player.setSource(DeviceFileSource(path));
      final d = await completer.future
          .timeout(const Duration(seconds: 4), onTimeout: () => Duration.zero);
      if (d > Duration.zero) return d;
      return await player.getDuration(); // fallback probe
    } catch (_) {
      return null;
    } finally {
      await sub.cancel();
      await player.dispose();
    }
  }

  static int _counter = 0;
  static String _stamp() => '${DateTime.now().microsecondsSinceEpoch}_${_counter++}';

  static String _cleanName(String fileName) {
    var n = fileName.split('/').last;
    final dot = n.lastIndexOf('.');
    if (dot > 0) n = n.substring(0, dot);
    n = n.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    if (n.isEmpty) return 'My clip';
    return n.length > 24 ? n.substring(0, 24) : n;
  }
}
