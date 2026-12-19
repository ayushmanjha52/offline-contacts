import 'dart:async';

/// Runs async tasks one at a time, in the order they were requested.
///
/// The repository's mutations and the sync engine's flush share one lock, so
/// a delete can never interleave with an in-flight create for the same row.
class AsyncLock {
  Future<void> _last = Future<void>.value();

  Future<T> synchronized<T>(Future<T> Function() task) {
    final previous = _last;
    final completer = Completer<void>();
    _last = completer.future;
    return previous.then((_) => task()).whenComplete(completer.complete);
  }
}
