import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NetworkState {
  final bool isClient;
  final String? serverUrl;

  const NetworkState({this.isClient = false, this.serverUrl});
}

/// The web version has no local library: it can only be a client of a
/// phone/PC that is sharing its videos.
const bool kClientOnly = kIsWeb;

class NetworkStateNotifier extends StateNotifier<NetworkState> {
  NetworkStateNotifier() : super(const NetworkState()) {
    if (kClientOnly) _restore();
  }

  static const _lastServerKey = 'last_server_url';

  /// "192.168.1.5:8080" -> "http://192.168.1.5:8080"; trailing "/" removed.
  static String normalizeUrl(String input) {
    var url = input.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) url = 'http://$url';
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// On web: connect to `?server=...` from the page address, or else to the
  /// last server used.
  Future<void> _restore() async {
    final fromUrl = Uri.base.queryParameters['server'];
    if (fromUrl != null && fromUrl.trim().isNotEmpty) {
      setClientMode(normalizeUrl(fromUrl));
      return;
    }
    final last = await lastServerUrl();
    if (last != null && mounted && !state.isClient) setClientMode(last);
  }

  static Future<String?> lastServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastServerKey);
  }

  void setClientMode(String url) {
    state = NetworkState(isClient: true, serverUrl: url);
    SharedPreferences.getInstance().then((p) => p.setString(_lastServerKey, url));
  }

  void setLocalMode() {
    state = const NetworkState(isClient: false);
  }
}

final networkStateProvider = StateNotifierProvider<NetworkStateNotifier, NetworkState>((ref) {
  return NetworkStateNotifier();
});
