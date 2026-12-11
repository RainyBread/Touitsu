import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/config/app_config.dart';
import 'package:touitsu/core/state/ui_state.dart';
import 'package:touitsu/ui/theme/tokens.dart';

void main() {
  test('config and UI state defaults survive normalization', () {
    const config = AppConfig();
    expect(config.masonryMode, 'row');
    expect(config.coverageEnabled, isTrue);
    const ui = UiState();
    expect(ui.pitchMode, 'inflected');
    expect(ui.matchMode, 'full');
    expect(ui.selectionReading, isTrue);
    final restored = UiState.fromJson(ui.toJson());
    expect(restored.resultView, 'cluster');
    expect(restored.useDeinflect, isTrue);
    expect(restored.selectionReading, isTrue);
  });

  test('selection reading defaults on but an explicit off survives', () {
    final defaults = UiState.fromJson(const {});
    expect(defaults.selectionReading, isTrue);
    final off = UiState.fromJson(const {
      'uiVersion': 3,
      'selectionReading': false,
    });
    expect(off.selectionReading, isFalse);
    final legacy = UiState.fromJson(const {
      'uiVersion': 2,
      'selectionReading': false,
    });
    expect(legacy.selectionReading, isTrue);
  });

  test('switch off state uses a dark thumb and track', () {
    final theme = TouitsuTheme.build(TouitsuPalette.light);
    final thumb = theme.switchTheme.thumbColor?.resolve(const <WidgetState>{});
    final track = theme.switchTheme.trackColor?.resolve(const <WidgetState>{});
    expect(thumb, const Color(0xff4d5661));
    expect(track, const Color(0xffaeb7c2));
  });
}
