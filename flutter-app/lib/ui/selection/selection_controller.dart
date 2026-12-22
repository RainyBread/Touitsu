import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

class SelectionController extends ChangeNotifier {
  String? text;
  Rect? globalRect;
  bool visible = false;

  /// Optional layer-level handler (Peek → ribbon → bubble). Returns true when
  /// the Escape key was consumed without dismissing the whole selection.
  bool Function()? escapeHandler;

  void show({required String selectionText, required Rect rect}) {
    final cleaned = selectionText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) {
      hide();
      return;
    }
    text = cleaned;
    globalRect = rect;
    visible = true;
    notifyListeners();
  }

  void hide() {
    if (!visible) return;
    visible = false;
    text = null;
    globalRect = null;
    notifyListeners();
  }

  /// Handles Escape from a hardware keyboard: collapse one layer per press,
  /// then hide the selection stack.
  void handleEscape() {
    if (!visible) return;
    final handler = escapeHandler;
    if (handler != null && handler()) return;
    hide();
  }
}
