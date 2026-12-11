import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

class SelectionController extends ChangeNotifier {
  String? text;
  Rect? globalRect;
  bool visible = false;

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
}
