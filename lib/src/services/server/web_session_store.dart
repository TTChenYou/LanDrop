import '../../models/web_portal_models.dart';
import '../../utils/security.dart';

/// Browser sessions and the short-lived links they use to download files.
class WebSessionStore {
  WebSessionStore({DateTime Function() clock = DateTime.now}) : _clock = clock;

  static const _maximumSessions = 16;
  static const _sessionLifetime = Duration(hours: 12);

  /// Long enough to resume a large download, short enough to be useless later.
  static const ticketLifetime = Duration(hours: 1);

  final DateTime Function() _clock;
  final Map<String, WebSession> _sessions = {};
  final Map<String, _DownloadTicket> _tickets = {};

  /// Latest activity per browser, newest first.
  List<WebClientInfo> get clients {
    _prune();
    final latest = <String, WebSession>{};
    for (final session in _sessions.values) {
      final previous = latest[session.id];
      if (previous == null || session.lastSeen.isAfter(previous.lastSeen)) {
        latest[session.id] = session;
      }
    }
    return latest.values
        .map(
          (session) => WebClientInfo(
            id: session.id,
            name: session.name,
            host: session.host,
            lastSeen: session.lastSeen,
          ),
        )
        .toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
  }

  /// Registers a browser and returns its bearer token.
  String open({
    required String id,
    required String name,
    required String host,
  }) {
    _prune();
    if (_sessions.length >= _maximumSessions) {
      final oldest = _sessions.entries.reduce(
        (a, b) => a.value.lastSeen.isBefore(b.value.lastSeen) ? a : b,
      );
      _sessions.remove(oldest.key);
    }
    final token = randomToken();
    _sessions[tokenHash(token)] = WebSession._(
      id: id,
      name: name,
      host: host,
      lastSeen: _clock(),
    );
    return token;
  }

  WebSession? find({required String token, required String clientId}) {
    _prune();
    final session = _sessions[tokenHash(token)];
    return session != null && session.id == clientId ? session : null;
  }

  /// Marks activity and returns whether the visible client list changed.
  bool touch(WebSession session, String host) {
    final now = _clock();
    final changed =
        session.host != host ||
        now.difference(session.lastSeen) >= WebClientInfo.onlineWindow;
    session
      ..host = host
      ..lastSeen = now;
    return changed;
  }

  /// A link is needed because `<a download>` cannot send an auth header.
  String issueTicket(String shareId) {
    _prune();
    final ticket = randomToken();
    _tickets[tokenHash(ticket)] = _DownloadTicket(
      shareId,
      _clock().add(ticketLifetime),
    );
    return ticket;
  }

  String? shareIdForTicket(String ticket) {
    _prune();
    return _tickets[tokenHash(ticket)]?.shareId;
  }

  void clear() {
    _sessions.clear();
    _tickets.clear();
  }

  void _prune() {
    final now = _clock();
    final cutoff = now.subtract(_sessionLifetime);
    _sessions.removeWhere((_, session) => session.lastSeen.isBefore(cutoff));
    _tickets.removeWhere((_, ticket) => ticket.expires.isBefore(now));
  }
}

class WebSession {
  WebSession._({
    required this.id,
    required this.name,
    required this.host,
    required this.lastSeen,
  });

  final String id;
  final String name;
  String host;
  DateTime lastSeen;
}

class _DownloadTicket {
  const _DownloadTicket(this.shareId, this.expires);

  final String shareId;
  final DateTime expires;
}
