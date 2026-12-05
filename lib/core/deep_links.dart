import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// Where a link should take the user.
sealed class LinkTarget {
  const LinkTarget();
}

/// One lead. Who may see it is still decided by the server.
class LeadLink extends LinkTarget {
  final String id;
  const LeadLink(this.id);
  @override
  bool operator ==(Object other) => other is LeadLink && other.id == id;
  @override
  int get hashCode => id.hashCode;
  @override
  String toString() => 'LeadLink($id)';
}

enum LinkPage { dashboard, leads, notifications, calendar, settings }

class PageLink extends LinkTarget {
  final LinkPage page;
  const PageLink(this.page);
  @override
  bool operator ==(Object other) => other is PageLink && other.page == page;
  @override
  int get hashCode => page.hashCode;
  @override
  String toString() => 'PageLink($page)';
}

/// The web app's address: its notification links use its own page paths
/// (`/leads/<id>`), so the app reads those too.
const webHost = 'app.brandvaro.com';
const appScheme = 'brandvaro';

final _uuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

/// Reads `brandvaro://leads/<id>`, `brandvaro://notifications`,
/// `https://app.brandvaro.com/leads/<id>` and the like. Anything else,
/// including sign-in callbacks, is not for us: null.
LinkTarget? parseLink(Uri u) {
  final List<String> parts;
  if (u.scheme == appScheme) {
    // brandvaro://leads/<id> puts "leads" in the host; brandvaro:///leads/<id> does not.
    parts = [if (u.host.isNotEmpty) u.host, ...u.pathSegments];
  } else if (u.scheme == 'https' && u.host == webHost) {
    parts = u.pathSegments;
  } else {
    return null;
  }
  final p = [for (final s in parts) if (s.isNotEmpty) s.toLowerCase()];
  if (p.isEmpty) return const PageLink(LinkPage.dashboard);
  switch (p) {
    case ['leads' || 'lead', final id] when _uuid.hasMatch(id):
      return LeadLink(id);
    case ['leads']:
      return const PageLink(LinkPage.leads);
    case ['notifications']:
      return const PageLink(LinkPage.notifications);
    case ['calendar']:
      return const PageLink(LinkPage.calendar);
    case ['settings']:
      return const PageLink(LinkPage.settings);
    case ['dashboard']:
      return const PageLink(LinkPage.dashboard);
  }
  return null;
}

/// Catches links that open the app, from a cold start or while it runs.
/// The newest one waits in [pending] until a signed-in screen takes it, so
/// nothing opens before the account and its dealership scope are loaded.
class DeepLinks {
  final Stream<Uri> _stream;
  final Future<Uri?> Function() _initial;
  final pending = ValueNotifier<LinkTarget?>(null);
  StreamSubscription<Uri>? _sub;

  DeepLinks({Stream<Uri>? stream, Future<Uri?> Function()? initial})
      : _stream = stream ?? AppLinks().uriLinkStream,
        _initial = initial ?? AppLinks().getInitialLink;

  /// A stand-in that never receives links (tests, platforms without them).
  DeepLinks.none()
      : _stream = const Stream.empty(),
        _initial = (() async => null);

  Future<void> start() async {
    _sub ??= _stream.listen(_take, onError: (_) {});
    try {
      final first = await _initial();
      if (first != null) _take(first);
    } catch (_) {
      // No link plugin on this platform: links just don't open.
    }
  }

  // The plugin can report the cold-start link both ways; open it once.
  String? _last;
  DateTime _lastAt = DateTime(2000);

  void _take(Uri u) {
    final now = DateTime.now();
    if ('$u' == _last && now.difference(_lastAt) < const Duration(seconds: 3)) return;
    _last = '$u';
    _lastAt = now;
    final t = parseLink(u);
    if (t != null) pending.value = t;
  }

  /// Hands over the waiting link once; null when there is none.
  LinkTarget? take() {
    final t = pending.value;
    pending.value = null;
    return t;
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    pending.dispose();
  }
}
