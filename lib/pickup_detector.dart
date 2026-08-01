import 'dart:math' as math;

/// The single, fixed detection sensitivity for the whole app (0..1).
/// Higher = triggers on a smaller lift. The app no longer exposes a slider.
const double kFixedSensitivity = 0.6;

/// What the detector decided on a given sensor sample.
enum PickupEvent { none, pickedUp, putDown }

/// Three-state machine that turns **raw accelerometer** samples into pick-up /
/// put-down events, designed to ignore table nudges and slides.
///
/// From each raw sample (gravity included) we derive, using a gravity low-pass:
///   * motion    = |raw - gravity|                    (how much it's handled)
///   * vertical  = |(raw - gravity) · gravityUnit|    (motion ALONG gravity)
///   * flatness  = |gravity.z| / |gravity|            (1 = lying flat)
///
/// The two ideas that reject false pick-ups:
///   1. A real lift accelerates the phone *vertically*; sliding it across the
///      table is *horizontal*. So a lift only becomes a candidate when the
///      **vertical** motion (not just any motion) crosses [pickupThreshold].
///   2. A touch/nudge settles back flat-and-still quickly, while a real lift
///      keeps going (held/tilted). So a candidate must survive a short
///      [confirmWindow] — or clearly tilt — before it fires the pick-up sound.
///      A candidate that settles flat-and-still is cancelled silently, so a
///      nudge never produces a spurious pick-up→put-down pair.
///
///   RESTING   --vertical motion > pickupThreshold-->            CANDIDATE
///   CANDIDATE --tilts, or stays un-settled past confirmWindow--> LIFTED  => pickedUp
///   CANDIDATE --settles flat & still-->                          RESTING (no sound)
///   LIFTED    --flat & still for restDuration-->                 RESTING => putDown
class PickupDetector {
  PickupDetector({double sensitivity = 0.5}) {
    setSensitivity(sensitivity);
  }

  // Tunables.
  late double pickupThreshold; // vertical accel (m/s^2) that begins a lift
  late double restThreshold; // below this motion = "still" (candidate logic)
  // A surface is dead-still; a hand always has micro-tremor. Put-down requires
  // motion below this much stricter floor, so holding the phone flat-and-still
  // in mid-air does NOT count as being set down. Calibrated from device logs:
  // a table rests at ~0.02–0.08; a held hand only dips this low momentarily.
  double surfaceStillThreshold = 0.10;
  double flatThreshold = 0.86; // |gz|/|g| above => lying flat on a surface
  double tiltConfirm = 0.80; // flatness below => clearly tilted (confirm lift)
  Duration confirmWindow = const Duration(milliseconds: 300);
  // Must stay dead-still this long: a table holds it easily, a hand's tremor
  // spikes above the floor within this window and restarts the timer.
  Duration restDuration = const Duration(milliseconds: 350);
  Duration cooldown = const Duration(milliseconds: 600);

  // Last computed signals, exposed for tuning/telemetry.
  double lastMotion = 0;
  double lastVertical = 0;
  double lastFlatness = 0;

  // Gravity estimate (low-pass filtered raw accel).
  static const double _gAlpha = 0.85;
  double? _gx, _gy, _gz;

  static const int _resting = 0;
  static const int _candidate = 1;
  static const int _lifted = 2;
  int _state = _resting;

  int? _candidateSinceMs; // when the current lift-candidate began
  int? _flatStillSinceMs; // when the phone became flat-and-still while lifted
  int _lastEventMs = -1000000; // far in the past so we don't start in cooldown

  bool get isLifted => _state == _lifted;

  /// sensitivity in [0,1]. Higher = triggers on a smaller lift.
  void setSensitivity(double s) {
    s = s.clamp(0.0, 1.0);
    // Vertical-lift threshold: firm lift (~3.0) at 0, gentle (~0.8) at 1.
    pickupThreshold = 3.0 - 2.2 * s;
    // "Still" cutoff, a little looser at high sensitivity.
    restThreshold = 0.6 - 0.3 * s;
  }

  /// Reset to "phone is resting" — call this when arming while it's on a table.
  void reset() {
    _state = _resting;
    _candidateSinceMs = null;
    _flatStillSinceMs = null;
    _lastEventMs = -1000000;
    _gx = _gy = _gz = null;
  }

  /// Feed one RAW accelerometer sample (gravity included). [nowMs] = timestamp.
  PickupEvent update(double ax, double ay, double az, int nowMs) {
    // Update the gravity estimate.
    if (_gx == null) {
      _gx = ax;
      _gy = ay;
      _gz = az;
    } else {
      _gx = _gAlpha * _gx! + (1 - _gAlpha) * ax;
      _gy = _gAlpha * _gy! + (1 - _gAlpha) * ay;
      _gz = _gAlpha * _gz! + (1 - _gAlpha) * az;
    }

    final gMag = math.sqrt(_gx! * _gx! + _gy! * _gy! + _gz! * _gz!);
    final lx = ax - _gx!, ly = ay - _gy!, lz = az - _gz!;
    final motion = math.sqrt(lx * lx + ly * ly + lz * lz);
    // Component of motion along the gravity axis (i.e. vertical / lift motion).
    final vertical =
        gMag > 0 ? ((lx * _gx! + ly * _gy! + lz * _gz!) / gMag).abs() : 0.0;
    final flatness = gMag > 0 ? _gz!.abs() / gMag : 0.0;
    lastMotion = motion;
    lastVertical = vertical;
    lastFlatness = flatness;
    // Candidate-cancel uses the looser "still"; put-down uses the strict floor.
    final flatAndStill = motion < restThreshold && flatness > flatThreshold;
    final restingOnSurface =
        motion < surfaceStillThreshold && flatness > flatThreshold;
    final inCooldown = nowMs - _lastEventMs < cooldown.inMilliseconds;

    switch (_state) {
      case _resting:
        // Only a *vertical* jolt starts a lift candidate; a horizontal slide
        // across the table has almost no vertical component and is ignored.
        if (!inCooldown && vertical > pickupThreshold) {
          _state = _candidate;
          _candidateSinceMs = nowMs;
        }
        return PickupEvent.none;

      case _candidate:
        // Clearly tilted => definitely picked up; confirm immediately.
        if (flatness < tiltConfirm) {
          return _confirmPickup(nowMs);
        }
        // Settled back flat & still => it was a nudge/slide; cancel silently.
        if (flatAndStill) {
          _state = _resting;
          _candidateSinceMs = null;
          return PickupEvent.none;
        }
        // Still being handled past the confirmation window => confirm.
        if (nowMs - _candidateSinceMs! >= confirmWindow.inMilliseconds) {
          return _confirmPickup(nowMs);
        }
        return PickupEvent.none;

      case _lifted:
      default:
        // Put-down only when the phone is flat AND dead-still (on a surface) —
        // hand tremor keeps it above the floor, so holding it flat in mid-air
        // won't trigger. Any tremor spike restarts the timer.
        if (restingOnSurface) {
          _flatStillSinceMs ??= nowMs;
          final heldFor = nowMs - _flatStillSinceMs!;
          if (!inCooldown && heldFor >= restDuration.inMilliseconds) {
            _state = _resting;
            _flatStillSinceMs = null;
            _lastEventMs = nowMs;
            return PickupEvent.putDown;
          }
        } else {
          _flatStillSinceMs = null; // moved or tilted again; restart the timer
        }
        return PickupEvent.none;
    }
  }

  PickupEvent _confirmPickup(int nowMs) {
    _state = _lifted;
    _candidateSinceMs = null;
    _flatStillSinceMs = null;
    _lastEventMs = nowMs;
    return PickupEvent.pickedUp;
  }

  /// Convenience: magnitude of a 3-axis vector.
  static double magnitude(double x, double y, double z) =>
      math.sqrt(x * x + y * y + z * z);
}
