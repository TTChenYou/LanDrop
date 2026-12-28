/// Protects the short pairing code against guessing.
///
/// A four digit code is only as strong as the limit on attempts. One address
/// gets [perSourceLimit] tries a minute, and [failureLimit] wrong codes in a
/// row from anywhere pause pairing until the user asks for a new code or
/// [lockDuration] has passed.
class PairingGuard {
  PairingGuard({
    this.perSourceLimit = 6,
    this.failureLimit = 10,
    this.lockDuration = const Duration(minutes: 10),
    DateTime Function() clock = DateTime.now,
  }) : _clock = clock;

  static const _window = Duration(minutes: 1);

  final int perSourceLimit;
  final int failureLimit;
  final Duration lockDuration;
  final DateTime Function() _clock;
  final Map<String, List<DateTime>> _attempts = {};
  int _failures = 0;
  DateTime? _lockedUntil;

  bool get isLocked {
    final until = _lockedUntil;
    if (until == null) return false;
    if (_clock().isBefore(until)) return true;
    reset();
    return false;
  }

  /// Counts one attempt and returns whether it may proceed.
  bool allow(String source) {
    final now = _clock();
    final cutoff = now.subtract(_window);
    _attempts.removeWhere((_, times) {
      times.removeWhere((time) => time.isBefore(cutoff));
      return times.isEmpty;
    });
    final times = _attempts.putIfAbsent(source, () => []);
    if (times.length >= perSourceLimit) return false;
    times.add(now);
    return true;
  }

  /// Returns true when this failure is the one that locks pairing.
  bool recordFailure() {
    _failures++;
    if (_failures < failureLimit) return false;
    _failures = 0;
    _lockedUntil = _clock().add(lockDuration);
    return true;
  }

  void reset() {
    _failures = 0;
    _lockedUntil = null;
  }
}
