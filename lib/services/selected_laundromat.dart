import 'package:flutter/foundation.dart';

/// Tracks which laundromat the signed-in person currently has "open" in
/// their Home tab. Each role's shell provides its own instance of this, so
/// switching laundromats doesn't require re-searching every time Home is
/// tapped — only when "Switch Laundromat" is used from the Menu.
class SelectedLaundromat extends ChangeNotifier {
  String? laundromatId;

  void select(String id) {
    laundromatId = id;
    notifyListeners();
  }

  void reset() {
    laundromatId = null;
    notifyListeners();
  }
}
