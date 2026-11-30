import 'dart:collection';
import 'dart:math' as math;

/// Physics for the "liquid" tab-selection pill.
///
/// Positions are in tab units (0 = first tab). Four coupled channels run in
/// one per-frame step, integrated with semi-implicit Euler in 1/240 s
/// sub-steps so long frames stay stable:
///
/// * **travel**   – carries the pill to the target tab (k 280, c 31.4)
/// * **lift X/Y** – inflates the pill past the bar while it travels
///                  (k 250, c 19.0 / 22.1 → under-damped, it dips and
///                  rebounds when it lands)
/// * **material** – how much the pill reads as raised glass vs a flat fill
///                  (k 1000, c 63.3 → critical)
///
/// While travelling, the pill also squashes/stretches from its measured
/// acceleration (±12 %). The lift is released at 92 % of the trip so the pill
/// lands just as it arrives.
class LiquidPillPhysics {
  LiquidPillPhysics({required this.count, int index = 0})
      : assert(count > 0),
        pos = index.toDouble(),
        target = index.toDouble();

  final int count;

  // travel
  double pos;
  double vel = 0;
  double target;

  // lift
  double liftX = 0, liftXv = 0;
  double liftY = 0, liftYv = 0;

  // glass material presence 0..1
  double material = 0, materialV = 0;

  /// Deformation: positive = wider & flatter, negative = narrower & taller.
  double deform = 0;

  bool held = false;
  bool dragging = false;

  double _dragTarget = 0;
  double _travelStart = 0;
  bool _travelling = false;
  double _clock = 0;
  final _samples = ListQueue<(double, double)>();

  static const travelK = 280.0, travelC = 31.4;
  static const liftK = 250.0, liftXC = 19.0, liftYC = 22.1;
  static const materialK = 1000.0, materialC = 63.3;
  static const handoverStart = 0.92;
  static const deformGain = 0.00007;
  static const deformMax = 0.12;
  static const _subStep = 1 / 240;

  int get maxIndex => count - 1;

  /// Index the pill is currently closest to.
  int get nearestIndex => pos.round().clamp(0, maxIndex);

  /// Start a trip to [index]. Re-targeting mid-flight keeps velocity.
  void tapTo(int index) {
    final t = index.clamp(0, maxIndex).toDouble();
    if ((t - pos).abs() < 0.001 && !dragging) {
      // Re-select: a small "breath" instead of a trip.
      target = t;
      liftXv += 2.2;
      liftYv += 2.2;
      return;
    }
    target = t;
    _travelStart = pos;
    _travelling = true;
    held = true;
  }

  /// Jump straight to [index] with no motion (reduce-motion / init).
  void snapTo(int index) {
    pos = target = index.clamp(0, maxIndex).toDouble();
    vel = 0;
    liftX = liftXv = liftY = liftYv = 0;
    material = materialV = 0;
    deform = 0;
    held = dragging = _travelling = false;
    _samples.clear();
  }

  void startDrag(double position) {
    dragging = true;
    held = true;
    _travelling = false;
    _dragTarget = position.clamp(0, maxIndex.toDouble());
  }

  void updateDrag(double position) {
    _dragTarget = position.clamp(0, maxIndex.toDouble());
  }

  /// Ends a drag and lands on the nearest tab. Returns that index.
  int endDrag() {
    dragging = false;
    final i = nearestIndex;
    target = i.toDouble();
    _travelStart = pos;
    final span = (target - pos).abs();
    _travelling = span > 0.001;
    if (!_travelling) held = false;
    return i;
  }

  bool get settled =>
      !dragging &&
      !held &&
      (pos - target).abs() < 0.003 &&
      vel.abs() < 0.05 &&
      liftX.abs() < 0.0008 &&
      liftXv.abs() < 0.01 &&
      liftY.abs() < 0.0008 &&
      liftYv.abs() < 0.01 &&
      material < 0.002 &&
      deform.abs() < 0.0015;

  /// Advance the simulation by [dt] seconds. [pxPerTab] converts tab units to
  /// logical pixels for the acceleration-based squash.
  void step(double dt, {double pxPerTab = 100}) {
    if (dt <= 0) return;
    dt = math.min(dt, 0.05);
    var remaining = dt;
    while (remaining > 1e-9) {
      final h = math.min(_subStep, remaining);
      remaining -= h;
      _clock += h;

      if (dragging) {
        // Follow the finger with exponential smoothing (τ = 50 ms).
        final a = 1 - math.exp(-h / 0.05);
        final next = pos + (_dragTarget - pos) * a;
        vel = (next - pos) / h;
        pos = next;
      } else {
        vel += (-travelK * (pos - target) - travelC * vel) * h;
        pos += vel * h;
      }

      if (_travelling && !dragging) {
        final span = (target - _travelStart).abs();
        final progress = span < 1e-6 ? 1.0 : 1 - (target - pos).abs() / span;
        if (progress >= handoverStart) {
          held = false;
          _travelling = false;
        }
      }

      final lt = held ? 1.0 : 0.0;
      liftXv += (-liftK * (liftX - lt) - liftXC * liftXv) * h;
      liftX += liftXv * h;
      liftYv += (-liftK * (liftY - lt) - liftYC * liftYv) * h;
      liftY += liftYv * h;
      materialV += (-materialK * (material - lt) - materialC * materialV) * h;
      material = (material + materialV * h).clamp(0.0, 1.0);

      _samples.addLast((_clock, pos * pxPerTab));
      while (_samples.isNotEmpty && _clock - _samples.first.$1 > 0.3) {
        _samples.removeFirst();
      }
    }

    // Mean acceleration over the 0.3 s window (three-point estimate).
    var devTarget = 0.0;
    if (_samples.length >= 6) {
      final a = _samples.first;
      final b = _samples.elementAt(_samples.length ~/ 2);
      final c = _samples.last;
      final dt1 = b.$1 - a.$1, dt2 = c.$1 - b.$1;
      if (dt1 > 1e-4 && dt2 > 1e-4) {
        final v1 = (b.$2 - a.$2) / dt1;
        final v2 = (c.$2 - b.$2) / dt2;
        final acc = (v2 - v1) / ((dt1 + dt2) / 2);
        devTarget = (acc * deformGain).clamp(-deformMax, deformMax);
      }
    }
    // During a tap trip the pill stretches along its travel the whole way.
    if (_travelling || held) devTarget = devTarget.abs();
    if (!held && !dragging && (pos - target).abs() < 0.003) devTarget = 0;
    final tau = _travelling ? 0.25 : 0.18;
    deform += (devTarget - deform) * (1 - math.exp(-dt / tau));
  }
}
