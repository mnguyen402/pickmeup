import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio_util.dart';
import '../entitlement.dart';
import '../pickup_detector.dart';
import '../service.dart';
import '../sounds.dart';
import '../theme.dart';
import '../widgets/pulse_ring.dart';
import 'paywall_screen.dart';
import 'sound_picker_sheet.dart';

enum _LastEvent { none, pickedUp, putDown }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final AudioPlayer _preview = AudioPlayer();
  final AudioPlayer _fgPlayer = AudioPlayer(); // free-tier in-app playback
  late final PickupDetector _fgDetector;
  StreamSubscription? _fgSub; // free-tier foreground sensor subscription
  Plan _plan = Plan.free;
  bool _running = false;
  bool _permsOk = false;
  _LastEvent _last = _LastEvent.none;
  List<String> _pickupSounds = const [defaultPickupSound];
  List<String> _putdownSounds = const [defaultPutdownSound];

  @override
  void initState() {
    super.initState();
    _fgDetector = PickupDetector()..setSensitivity(kFixedSensitivity);
    WidgetsBinding.instance.addObserver(this);
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    _stopForegroundListening();
    _preview.dispose();
    _fgPlayer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Free tier only listens while the app is open: pause on background,
    // resume on foreground. Paid tiers run in the service and are unaffected.
    if (_plan.allowsBackground || !_running) return;
    if (state == AppLifecycleState.resumed) {
      _startForegroundListening();
    } else {
      _stopForegroundListening();
    }
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final plan = await Entitlement.current();
    final serviceRunning = await FlutterForegroundTask.isRunningService;
    // A free user should never have a background service running (e.g. after a
    // downgrade) — stop any stray one.
    if (!plan.allowsBackground && serviceRunning) {
      await MoanService.stop();
    }
    final perms = await _checkPerms();
    if (!mounted) return;
    final pickup = loadSelection(
        prefs, Prefs.pickupSounds, Prefs.pickupSound, defaultPickupSound,
        plan: plan);
    final putdown = loadSelection(
        prefs, Prefs.putdownSounds, Prefs.putdownSound, defaultPutdownSound,
        plan: plan);
    setState(() {
      _plan = plan;
      _pickupSounds = pickup;
      _putdownSounds = putdown;
      _running = plan.allowsBackground && serviceRunning;
      _permsOk = perms;
    });
    // Persist any reset/migration so the service reads the same entitled list.
    await prefs.setString(Prefs.pickupSounds, encodeSoundList(pickup));
    await prefs.setString(Prefs.putdownSounds, encodeSoundList(putdown));
  }

  // ---- Free-tier foreground listening (no service, no notification) ----
  void _startForegroundListening() {
    _fgSub?.cancel();
    _fgDetector.reset();
    _fgSub = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
        .listen((e) {
      final ev = _fgDetector.update(
          e.x, e.y, e.z, DateTime.now().millisecondsSinceEpoch);
      if (ev == PickupEvent.pickedUp) {
        setState(() => _last = _LastEvent.pickedUp);
        _playEvent(_pickupSounds);
      } else if (ev == PickupEvent.putDown) {
        setState(() => _last = _LastEvent.putDown);
        _playEvent(_putdownSounds);
      }
    });
  }

  void _stopForegroundListening() {
    _fgSub?.cancel();
    _fgSub = null;
  }

  Future<void> _playEvent(List<String> sounds) async {
    final id = pickRandomSound(sounds);
    if (id == null) return;
    await _fgPlayer.stop();
    await _fgPlayer.play(sourceFor(id));
  }

  void _onTaskData(Object data) {
    if (data is! String) return;
    setState(() {
      if (data == 'picked_up') _last = _LastEvent.pickedUp;
      if (data == 'put_down') _last = _LastEvent.putDown;
    });
  }

  Future<bool> _checkPerms() async {
    final notif = await FlutterForegroundTask.checkNotificationPermission();
    final notifOk = notif == NotificationPermission.granted;
    if (!Platform.isAndroid) return notifOk;
    final battOk = await FlutterForegroundTask.isIgnoringBatteryOptimizations;
    return notifOk && battOk;
  }

  Future<void> _requestPerms() async {
    final notif = await FlutterForegroundTask.checkNotificationPermission();
    if (notif != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    if (Platform.isAndroid &&
        !await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
    final ok = await _checkPerms();
    if (mounted) setState(() => _permsOk = ok);
  }

  Future<void> _arm() async {
    if (_plan.allowsBackground) {
      // Paid: background listening via the foreground service.
      await _requestPerms();
      if (!_permsOk) {
        _snack('Allow notifications and disable battery optimization to listen.');
        return;
      }
      await MoanService.start();
    } else {
      // Free: listen only while the app is open — no service, no notification.
      _startForegroundListening();
    }
    if (mounted) setState(() => _running = true);
  }

  Future<void> _disarm() async {
    _stopForegroundListening();
    if (await FlutterForegroundTask.isRunningService) {
      await MoanService.stop();
    }
    if (mounted) {
      setState(() {
        _running = false;
        _last = _LastEvent.none;
      });
    }
  }

  Future<void> _simulate() async {
    // Demo tap: alternate pickup / putdown and play a matching sound.
    final pickup = _last != _LastEvent.pickedUp;
    setState(() => _last = pickup ? _LastEvent.pickedUp : _LastEvent.putDown);
    await _previewSounds(pickup ? _pickupSounds : _putdownSounds);
  }

  Future<void> _previewSounds(List<String> sounds) async {
    await _preview.stop();
    final id = pickRandomSound(sounds);
    if (id == null) return; // "No sound" — nothing to play
    await _preview.play(sourceFor(id));
  }

  Future<void> _changeSound({required bool isPickup}) async {
    final current = isPickup ? _pickupSounds : _putdownSounds;
    await showSoundPickerSheet(
      context,
      isPickup: isPickup,
      current: current,
      plan: _plan,
      onChanged: (sounds) => _applySelection(isPickup: isPickup, sounds: sounds),
    );
  }

  /// Persist a chosen selection and apply it live to the running service.
  Future<void> _applySelection(
      {required bool isPickup, required List<String> sounds}) async {
    setState(() {
      if (isPickup) {
        _pickupSounds = sounds;
      } else {
        _putdownSounds = sounds;
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(isPickup ? Prefs.pickupSounds : Prefs.putdownSounds,
        encodeSoundList(sounds));
    FlutterForegroundTask.sendDataToTask(
        '${isPickup ? 'pickup' : 'putdown'}:${encodeSoundList(sounds)}');
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Re-read the plan after the paywall. If it changed while listening, switch
  /// cleanly between foreground (free) and background (paid) modes.
  Future<void> _reloadPlan() async {
    final plan = await Entitlement.current();
    if (!mounted || plan == _plan) return;
    final wasRunning = _running;
    await _disarm();
    // Downgrades may strand now-gated sounds (e.g. a Premium sound on Plus).
    final prefs = await SharedPreferences.getInstance();
    final pickup = loadSelection(
        prefs, Prefs.pickupSounds, Prefs.pickupSound, defaultPickupSound,
        plan: plan);
    final putdown = loadSelection(
        prefs, Prefs.putdownSounds, Prefs.putdownSound, defaultPutdownSound,
        plan: plan);
    await prefs.setString(Prefs.pickupSounds, encodeSoundList(pickup));
    await prefs.setString(Prefs.putdownSounds, encodeSoundList(putdown));
    setState(() {
      _plan = plan;
      _pickupSounds = pickup;
      _putdownSounds = putdown;
    });
    if (wasRunning) await _arm();
    if (mounted && plan.allowsBackground) {
      _snack('${plan.label} unlocked — it now listens with the app closed.');
    }
  }

  Future<void> _openPlans() async {
    await showPaywall(context, current: _plan);
    await _reloadPlan();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgBottom,
      body: AppBackground(
        glowAlign: _running ? Alignment.center : const Alignment(0, -0.55),
        glowIntensity: _running ? 0.8 : 0.5,
        child: SafeArea(
          child: _running ? _liveView() : _idleView(),
        ),
      ),
    );
  }

  // ---------- IDLE (screen 1) ----------
  Widget _idleView() {
    return Column(
      children: [
        BrandBar(actionLabel: 'View plans', onAction: _openPlans, emphasized: true),
        const SizedBox(height: 28),
        const PulseRing(size: 220),
        const Spacer(),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your phone knows when you lift it.', style: AppText.display),
              SizedBox(height: 16),
              Text(
                "One sound when you pick it up. Another when you set it down. "
                "That's the whole app.",
                style: AppText.body,
              ),
            ],
          ),
        ),
        const Spacer(flex: 2),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _infoCard(),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _bigButton('Wake It Up', _arm),
        ),
        const SizedBox(height: 12),
        Text(
          _plan.allowsBackground
              ? '${_plan.label} — listens with the app closed.'
              : 'Free while the app is open. No account.',
          style: AppText.footer,
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _infoCard() {
    final free = !_plan.allowsBackground;
    final title = free
        ? 'Free — while the app is open'
        : (_permsOk ? 'Ready to listen' : 'Physical activity access');
    final body = free
        ? 'It listens while PickMeUp is open. Upgrade to keep it going with the '
            'app closed and screen off.'
        : (_permsOk
            ? 'Notifications and background running are allowed.'
            : "Android asks next. It's how we feel the lift — "
                "nothing ever leaves your phone.");
    return GestureDetector(
      onTap: free
          ? () async {
              await showPaywall(context, current: _plan);
              await _reloadPlan();
            }
          : null,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.cardFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(free ? Icons.lock_open_rounded : Icons.sensors_rounded,
                color: AppColors.accent, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: AppColors.cream,
                          fontSize: 16,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(body, style: AppText.rowSub),
                ],
              ),
            ),
            if (free)
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
  }

  // ---------- LIVE (screen 3) ----------
  Widget _liveView() {
    final pickedUp = _last == _LastEvent.pickedUp;
    return Column(
      children: [
        BrandBar(actionLabel: 'View plans', onAction: _openPlans, live: true, emphasized: true),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(pickedUp ? 'Put me down.' : 'Pick me up.',
                  style: AppText.display),
              const SizedBox(height: 10),
              Text(
                pickedUp
                    ? 'Set it back on the table.'
                    : 'Lift the phone off the table.',
                style: AppText.body,
              ),
            ],
          ),
        ),
        Expanded(
          child: Center(
            child: PulseRing(
              size: 300,
              live: true,
              icon: pickedUp
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              onTap: _simulate,
            ),
          ),
        ),
        if (!_plan.allowsBackground)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: _upgradeNote(),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _soundCard(),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Tap the ring to simulate motion  ·  ',
                style: AppText.footer),
            GestureDetector(
              onTap: _disarm,
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                child: Text('Stop',
                    style: TextStyle(
                        color: AppColors.accentBright,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _upgradeNote() {
    return GestureDetector(
      onTap: _openPlans,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            const Icon(Icons.lock_open_rounded,
                color: AppColors.accentBright, size: 20),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Only listening while you’re here.',
                      style: TextStyle(
                          color: AppColors.cream,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                  SizedBox(height: 2),
                  Text('Upgrade to keep hearing it after you close the app.',
                      style: AppText.rowSub),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
  }

  String _selectionLabel(List<String> sounds) {
    if (sounds.isEmpty) return 'Off';
    if (sounds.length == 1) return soundNameForAsset(sounds.first);
    return '${sounds.length} sounds · random';
  }

  Widget _soundCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        children: [
          _soundRow('Pick up', _pickupSounds, isPickup: true),
          const Divider(height: 1, color: AppColors.cardBorder, indent: 16, endIndent: 16),
          _soundRow('Put down', _putdownSounds, isPickup: false),
        ],
      ),
    );
  }

  Widget _soundRow(String label, List<String> sounds, {required bool isPickup}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _previewSounds(sounds),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: const Icon(Icons.play_arrow_rounded,
                  color: AppColors.muted, size: 20),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: AppColors.cream,
                        fontSize: 17,
                        fontWeight: FontWeight.w600)),
                Text(_selectionLabel(sounds), style: AppText.rowSub),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => _changeSound(isPickup: isPickup),
            behavior: HitTestBehavior.opaque,
            child: const Text('Change',
                style: TextStyle(
                    color: AppColors.accentBright,
                    fontWeight: FontWeight.w600,
                    fontSize: 15)),
          ),
        ],
      ),
    );
  }

  // ---------- shared ----------
  Widget _bigButton(String label, VoidCallback onTap) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          padding: const EdgeInsets.symmetric(vertical: 18),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 0,
        ).copyWith(
          shadowColor: WidgetStateProperty.all(AppColors.glow),
          elevation: WidgetStateProperty.all(12),
        ),
        child: Text(label,
            style: const TextStyle(
                fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
      ),
    );
  }
}
