/// Addresses worth probing over HTTP, with a back-off for dead ones.
///
/// Addresses of paired devices and those typed in by the user are pinned.
/// Everything else was merely overheard on the network and is forgotten after a
/// few failures, so the list cannot grow without limit.
class AddressBook {
  AddressBook({DateTime Function() clock = DateTime.now}) : _clock = clock;

  static const _maximumEntries = 64;
  static const _failuresBeforeForgetting = 5;
  static const _maximumDelay = Duration(seconds: 30);

  final DateTime Function() _clock;
  final Map<String, _Entry> _entries = {};

  Iterable<String> get addresses => _entries.keys;

  /// [justHeard] means the device is talking right now, so waiting is pointless.
  void remember(
    String host,
    int port, {
    bool pinned = false,
    bool justHeard = false,
  }) {
    final trimmed = host.trim();
    if (trimmed.isEmpty || port < 1 || port > 65535) return;
    final address = '$trimmed:$port';
    final existing = _entries[address];
    if (existing != null) {
      existing.pinned |= pinned;
      if (justHeard) existing.nextProbe = _clock();
      return;
    }
    if (_entries.length >= _maximumEntries) {
      final victim = _entries.entries
          .where((entry) => !entry.value.pinned)
          .firstOrNull;
      if (victim == null) return;
      _entries.remove(victim.key);
    }
    _entries[address] = _Entry(pinned: pinned, nextProbe: _clock());
  }

  /// Addresses whose waiting time is over.
  List<String> due() {
    final now = _clock();
    return [
      for (final entry in _entries.entries)
        if (!entry.value.nextProbe.isAfter(now)) entry.key,
    ];
  }

  void succeeded(String address) {
    _entries[address]
      ?..failures = 0
      ..nextProbe = _clock();
  }

  void failed(String address) {
    final entry = _entries[address];
    if (entry == null) return;
    entry.failures++;
    if (!entry.pinned && entry.failures >= _failuresBeforeForgetting) {
      _entries.remove(address);
      return;
    }
    final seconds = 3 * (1 << entry.failures.clamp(0, 5));
    final delay = Duration(seconds: seconds);
    entry.nextProbe = _clock().add(
      delay > _maximumDelay ? _maximumDelay : delay,
    );
  }

  /// Skips all waiting times, for example after the network changed.
  void retryAllNow() {
    for (final entry in _entries.values) {
      entry.nextProbe = _clock();
    }
  }

  void clear() => _entries.clear();
}

class _Entry {
  _Entry({required this.pinned, required this.nextProbe});

  bool pinned;
  int failures = 0;
  DateTime nextProbe;
}
