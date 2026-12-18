import 'dart:async';

import 'package:flutter/foundation.dart';

/// Turns cubit streams into the single [Listenable] that GoRouter's
/// `refreshListenable` needs: whenever one of them emits, GoRouter runs its
/// `redirect` again (e.g. signed in, signed out, banned, password recovery).
class RouterRefreshStream extends ChangeNotifier {
  RouterRefreshStream(List<Stream<dynamic>> streams) {
    for (final stream in streams) {
      _subscriptions.add(stream.listen((_) => _schedule()));
    }
  }

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _pending = false;

  /// Several cubits often emit in the same frame (sign-in updates the user,
  /// the access rules and the profile); one redirect pass is enough.
  void _schedule() {
    if (_pending) return;
    _pending = true;
    scheduleMicrotask(() {
      _pending = false;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    super.dispose();
  }
}
