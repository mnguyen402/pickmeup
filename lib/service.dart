import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_util.dart';
import 'entitlement.dart';
import 'pickup_detector.dart';
import 'sounds.dart';

/// Preference keys shared between the UI isolate and the service isolate.
class Prefs {
  // Per-event sound selections, stored as JSON lists of sound ids.
  static const pickupSounds = 'pickup_sounds';
  static const putdownSounds = 'putdown_sounds';
  // Legacy single-value keys (migrated on read).
  static const pickupSound = 'pickup_sound';
  static const putdownSound = 'putdown_sound';
}

const defaultPickupSound = kDefaultPickupSound;
const defaultPutdownSound = kDefaultPutdownSound;

/// Load a per-event selection: prefer the new JSON list, else migrate the old
/// single value, then keep only sounds this [plan] may use. Falls back to
/// [fallback] when nothing entitled remains (but keeps an explicit empty = off).
List<String> loadSelection(
    SharedPreferences prefs, String newKey, String oldKey, String fallback,
    {required Plan plan}) {
  List<String> list;
  final json = prefs.getString(newKey);
  if (json != null) {
    list = decodeSoundList(json);
  } else {
    final old = prefs.getString(oldKey);
    list = (old == null) ? [fallback] : (old.isEmpty ? <String>[] : [old]);
  }
  final wasEmpty = list.isEmpty;
  list = list
      .where((a) => a.isNotEmpty && soundAllowedForPlan(tierForAsset(a), plan))
      .toList();
  if (list.isEmpty && !wasEmpty) return [fallback]; // all gated → default
  return list; // may be [] meaning "no sound"
}

/// Entry point for the foreground service isolate. Must be top-level.
@pragma('vm:entry-point')
void startCallback() {
  // This runs in a separate isolate. Initialize the binding so plugin channels
  // (sensors_plus, audioplayers) work here, then register plugins for it.
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.setTaskHandler(MoanTaskHandler());
}

/// Runs inside the foreground service isolate. Owns the sensor subscription,
/// the detector, and the audio player. Keeps working while the screen is off.
class MoanTaskHandler extends TaskHandler {
  final AudioPlayer _player = AudioPlayer();
  final PickupDetector _detector = PickupDetector();
  StreamSubscription? _accelSub;

  List<String> _pickupSounds = const [];
  List<String> _putdownSounds = const [];
  Plan _plan = Plan.free;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Load user settings (written by the UI isolate via SharedPreferences).
    final prefs = await SharedPreferences.getInstance();
    _plan = await Entitlement.cachedPlan();
    _detector.setSensitivity(kFixedSensitivity);
    _pickupSounds = loadSelection(
        prefs, Prefs.pickupSounds, Prefs.pickupSound, defaultPickupSound,
        plan: _plan);
    _putdownSounds = loadSelection(
        prefs, Prefs.putdownSounds, Prefs.putdownSound, defaultPutdownSound,
        plan: _plan);
    _detector.reset();

    // Media playback that works with the screen off and ignores the ringer
    // being on silent (we route through the media/alarm-like usage).
    await _player.setReleaseMode(ReleaseMode.stop);
    // Route through the normal media stream (audible with the screen off),
    // matching the in-app preview player that we confirmed works.
    await _player.setAudioContext(
      AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: false,
          stayAwake: true,
          contentType: AndroidContentType.music,
          usageType: AndroidUsageType.media,
          audioFocus: AndroidAudioFocus.gain,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: const {AVAudioSessionOptions.mixWithOthers},
        ),
      ),
    );

    // The core loop: every RAW accelerometer sample (gravity included, so the
    // detector can judge orientation) is fed to the detector.
    _accelSub = accelerometerEventStream(
      samplingPeriod: SensorInterval.uiInterval,
    ).listen(_onAccel, onError: (e) {
      FlutterForegroundTask.sendDataToMain('sensor_error: $e');
    });

    FlutterForegroundTask.sendDataToMain('armed');
  }

  void _onAccel(AccelerometerEvent e) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final event = _detector.update(e.x, e.y, e.z, nowMs);

    if (event == PickupEvent.pickedUp) {
      _play(_pickupSounds, 'picked_up');
    } else if (event == PickupEvent.putDown) {
      _play(_putdownSounds, 'put_down');
    }
  }

  Future<void> _play(List<String> sounds, String label) async {
    // Keep the notification static/quiet — don't rewrite it on every event.
    FlutterForegroundTask.sendDataToMain(label);
    // Backstop: only ever play sounds this plan is entitled to, then pick one
    // at random (a single-item list always plays the same sound).
    final allowed = sounds
        .where((a) => soundAllowedForPlan(tierForAsset(a), _plan))
        .toList();
    final id = pickRandomSound(allowed);
    if (id == null) return; // "no sound" or nothing entitled
    try {
      await _player.stop();
      await _player.play(sourceFor(id));
    } catch (err) {
      FlutterForegroundTask.sendDataToMain('play_error: $err');
    }
  }

  // Not used (we are event-driven by the sensor stream), but required override.
  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _accelSub?.cancel();
    await _player.dispose();
  }

  @override
  void onReceiveData(Object data) {
    // Live selection changes from the UI (JSON list) without a restart.
    if (data is String) {
      if (data.startsWith('pickup:')) {
        _pickupSounds = decodeSoundList(data.substring('pickup:'.length));
      } else if (data.startsWith('putdown:')) {
        _putdownSounds = decodeSoundList(data.substring('putdown:'.length));
      }
    }
  }

  @override
  void onNotificationButtonPressed(String id) {}

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }

  @override
  void onNotificationDismissed() {}
}

/// Helpers the UI isolate uses to configure, start and stop the service.
class MoanService {
  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        // New channelId so the MIN importance below actually applies (channel
        // importance is fixed once a channel has been created on the device).
        channelId: 'pickmeup_listener_min',
        channelName: 'PickMeUp',
        channelDescription: 'Keeps PickMeUp listening while armed.',
        // MIN = no sound, no status-bar icon; collapses to the bottom of the
        // shade. This is the least intrusive a foreground service is allowed
        // to be — Android requires a persistent notification while it runs.
        channelImportance: NotificationChannelImportance.MIN,
        priority: NotificationPriority.MIN,
        enableVibration: false,
        playSound: false,
        showWhen: false,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // We drive off the sensor stream, so no periodic timer is needed.
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );
  }

  static Future<ServiceRequestResult> start() async {
    if (await FlutterForegroundTask.isRunningService) {
      return FlutterForegroundTask.restartService();
    }
    return FlutterForegroundTask.startService(
      serviceId: 424242,
      serviceTypes: [ForegroundServiceTypes.specialUse],
      notificationTitle: 'PickMeUp',
      notificationText: 'Active in the background',
      callback: startCallback,
    );
  }

  static Future<ServiceRequestResult> stop() {
    return FlutterForegroundTask.stopService();
  }
}
