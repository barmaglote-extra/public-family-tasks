import 'dart:async';

import 'package:flutter/material.dart';

/// Global "data changed" signal.
///
/// Every write to the database (see `SQLLiteDB`) calls [notifyListeners], so
/// screens that display data only need to listen to this provider and reload.
/// Notifications are coalesced: a burst of writes (e.g. saving a task with
/// several subtasks) results in a single notification shortly after the last
/// write.
class UpdateProvider extends ChangeNotifier {
  static const Duration _debounce = Duration(milliseconds: 60);
  Timer? _timer;

  @override
  void notifyListeners() {
    _timer?.cancel();
    _timer = Timer(_debounce, () {
      _timer = null;
      super.notifyListeners();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
