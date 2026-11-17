import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Decides whether Android should send the back button / back gesture to
/// Flutter or close the app itself.
///
/// On Android 13+ (and by default when targeting Android 16) the system only
/// asks the app about "back" if the app said beforehand that it wants it.
/// Flutter's navigator reports this for its own pages only, so on the home
/// page back would close the app even while the player is expanded. This
/// combines both: back goes to Flutter if the navigator can pop OR the player
/// wants it (expanded, fullscreen or a panel is open).
class BackCoordinator {
  BackCoordinator._();

  static bool _navigatorCanPop = false;
  static bool _playerWantsBack = false;
  static bool? _lastSent;

  static void setNavigatorCanPop(bool value) {
    _navigatorCanPop = value;
    _apply();
  }

  static void setPlayerWantsBack(bool value) {
    _playerWantsBack = value;
    _apply();
  }

  static void _apply() {
    if (kIsWeb || !Platform.isAndroid) return;
    final handles = _navigatorCanPop || _playerWantsBack;
    if (_lastSent == handles) return;
    _lastSent = handles;
    SystemNavigator.setFrameworkHandlesBack(handles);
  }
}
