import 'package:flutter_test/flutter_test.dart';
import 'package:moanwhenpickupphone/pickup_detector.dart';

/// Feed a steady raw sample [count] times, 50ms apart, returning the last event.
PickupEvent feed(PickupDetector d, double ax, double ay, double az,
    {required int fromMs, int count = 6}) {
  var ev = PickupEvent.none;
  for (var i = 0; i < count; i++) {
    ev = d.update(ax, ay, az, fromMs + i * 50);
  }
  return ev;
}

/// Feed samples until [target] is seen or we pass [untilMs]; returns true if hit.
bool feedUntil(PickupDetector d, double ax, double ay, double az,
    {required int fromMs, required int untilMs, required PickupEvent target}) {
  for (var t = fromMs; t <= untilMs; t += 50) {
    if (d.update(ax, ay, az, t) == target) return true;
  }
  return false;
}

void main() {
  test('a real lift (vertical jolt, then held) fires pickedUp', () {
    final d = PickupDetector(sensitivity: 0.5);
    feed(d, 0, 0, 9.8, fromMs: 0); // resting flat
    d.update(0, 0, 13.5, 400); // upward jolt -> candidate
    // Held / still being moved (not flat-and-still) past the confirm window.
    final fired = feedUntil(d, 2.5, 0, 10.5,
        fromMs: 450, untilMs: 1000, target: PickupEvent.pickedUp);
    expect(fired, isTrue);
    expect(d.isLifted, isTrue);
  });

  test('sliding across the table does NOT pick up (horizontal motion)', () {
    final d = PickupDetector(sensitivity: 0.5);
    feed(d, 0, 0, 9.8, fromMs: 0);
    // Strong horizontal shove, phone stays flat (z ~ 9.8) the whole time.
    for (var t = 400; t <= 1500; t += 50) {
      expect(d.update(9.0, 0, 9.8, t), PickupEvent.none);
    }
    expect(d.isLifted, isFalse);
  });

  test('a tap/nudge that settles does NOT pick up (candidate cancels)', () {
    final d = PickupDetector(sensitivity: 0.5);
    feed(d, 0, 0, 9.8, fromMs: 0);
    d.update(0, 0, 13.5, 400); // brief vertical impulse -> candidate
    // Immediately settles flat & still again -> should cancel, no pickup.
    final picked = feedUntil(d, 0, 0, 9.8,
        fromMs: 450, untilMs: 1500, target: PickupEvent.pickedUp);
    expect(picked, isFalse);
    expect(d.isLifted, isFalse);
  });

  test('tilting the phone confirms a pickup quickly', () {
    final d = PickupDetector(sensitivity: 0.5);
    feed(d, 0, 0, 9.8, fromMs: 0);
    d.update(0, 0, 13.5, 400); // candidate
    // Sustained tilt (~45°) makes gravity lean off-axis -> flatness drops.
    final fired = feedUntil(d, 7, 0, 7,
        fromMs: 450, untilMs: 1500, target: PickupEvent.pickedUp);
    expect(fired, isTrue);
  });

  test('put down fires only after flat + still is sustained', () {
    final d = PickupDetector(sensitivity: 0.5);
    feed(d, 0, 0, 9.8, fromMs: 0);
    d.update(0, 0, 13.5, 400);
    feedUntil(d, 2.5, 0, 10.5,
        fromMs: 450, untilMs: 1000, target: PickupEvent.pickedUp);
    expect(d.isLifted, isTrue);
    // Lay it flat and still.
    final down = feedUntil(d, 0, 0, 9.8,
        fromMs: 1100, untilMs: 4000, target: PickupEvent.putDown);
    expect(down, isTrue);
    expect(d.isLifted, isFalse);
  });

  test('held tilted and still does NOT put down', () {
    final d = PickupDetector(sensitivity: 0.5);
    feed(d, 0, 0, 9.8, fromMs: 0);
    d.update(0, 0, 13.5, 400);
    feedUntil(d, 7, 0, 7, fromMs: 450, untilMs: 900, target: PickupEvent.pickedUp);
    expect(d.isLifted, isTrue);
    // Hold tilted and still for 3s -> flatness stays low -> no put-down.
    for (var t = 1000; t <= 4000; t += 50) {
      expect(d.update(7, 0, 7, t), PickupEvent.none);
    }
    expect(d.isLifted, isTrue);
  });

  test('higher sensitivity lowers the pickup threshold', () {
    final low = PickupDetector(sensitivity: 0.0);
    final high = PickupDetector(sensitivity: 1.0);
    expect(high.pickupThreshold, lessThan(low.pickupThreshold));
  });
}
