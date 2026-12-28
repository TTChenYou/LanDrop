import '../models/device_endpoint.dart';

/// Decides which devices are online and under which address.
///
/// A computer on both Wi-Fi and cable is heard under two addresses. The current
/// one is kept as long as it works; otherwise the device would flip between the
/// two every few seconds.
class Presence {
  Presence({
    this.onlineWindow = const Duration(seconds: 12),
    DateTime Function() clock = DateTime.now,
  }) : _clock = clock;

  final Duration onlineWindow;
  final DateTime Function() _clock;
  final Map<String, Map<String, _Sighting>> _sightings = {};
  final Map<String, String> _chosen = {};

  /// [reachable] means the device answered over HTTP, which is stronger
  /// evidence than a broadcast that anybody could have sent.
  void seen(DeviceEndpoint endpoint, {required bool reachable}) {
    final byAddress = _sightings.putIfAbsent(endpoint.id, () => {});
    final previous = byAddress[endpoint.address];
    final now = _clock();
    byAddress[endpoint.address] = _Sighting(
      endpoint: endpoint,
      lastSeen: now,
      lastReachable: reachable ? now : previous?.lastReachable,
    );
  }

  /// Online devices sorted by name.
  List<DeviceEndpoint> online() {
    final cutoff = _clock().subtract(onlineWindow);
    final result = <DeviceEndpoint>[];
    _sightings.removeWhere((id, byAddress) {
      byAddress.removeWhere((_, item) => item.lastSeen.isBefore(cutoff));
      if (byAddress.isEmpty) {
        _chosen.remove(id);
        return true;
      }
      final best = _best(byAddress, _chosen[id], cutoff);
      _chosen[id] = best.endpoint.address;
      result.add(best.endpoint);
      return false;
    });
    return result
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  void clear() {
    _sightings.clear();
    _chosen.clear();
  }

  _Sighting _best(
    Map<String, _Sighting> byAddress,
    String? current,
    DateTime cutoff,
  ) {
    bool reachable(_Sighting item) =>
        item.lastReachable != null && !item.lastReachable!.isBefore(cutoff);

    final kept = byAddress[current];
    if (kept != null && reachable(kept)) return kept;
    return byAddress.values.reduce((a, b) {
      if (reachable(a) != reachable(b)) return reachable(a) ? a : b;
      if (identical(a, kept) || identical(b, kept)) return kept!;
      return b.lastSeen.isAfter(a.lastSeen) ? b : a;
    });
  }
}

class _Sighting {
  const _Sighting({
    required this.endpoint,
    required this.lastSeen,
    required this.lastReachable,
  });

  final DeviceEndpoint endpoint;
  final DateTime lastSeen;
  final DateTime? lastReachable;
}
