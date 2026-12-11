import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/config/app_config.dart';
import 'package:touitsu/core/state/ui_state.dart';

void main() {
  test('config and UI state defaults survive normalization', () {
    const config = AppConfig();
    expect(config.masonryMode, 'row');
    expect(config.coverageEnabled, isTrue);
    const ui = UiState();
    expect(ui.pitchMode, 'inflected');
    expect(ui.matchMode, 'full');
    final restored = UiState.fromJson(ui.toJson());
    expect(restored.resultView, 'cluster');
    expect(restored.useDeinflect, isTrue);
  });
}
