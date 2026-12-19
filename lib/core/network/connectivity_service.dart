import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Tells the app whether a network interface is up.
///
/// This only knows about interfaces (Wi-Fi, mobile data), not whether the
/// API is reachable, so callers still handle request failures.
abstract interface class ConnectivityService {
  Future<bool> isOnline();

  /// Emits true/false when the online state changes (duplicates removed).
  Stream<bool> get onStatusChange;
}

class ConnectivityPlusService implements ConnectivityService {
  ConnectivityPlusService([Connectivity? connectivity])
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static bool _hasNetwork(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  @override
  Future<bool> isOnline() async =>
      _hasNetwork(await _connectivity.checkConnectivity());

  @override
  Stream<bool> get onStatusChange =>
      _connectivity.onConnectivityChanged.map(_hasNetwork).distinct();
}
