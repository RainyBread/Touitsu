import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/content/bridge_script.dart';

void main() {
  final document = buildFrameDocument(
    html: '<p>猫が好きです</p>',
    origin: 'http://127.0.0.1:1234',
    nonce: 'nonce42',
    strict: true,
    allowExternal: false,
  );

  test('entry bridge uses custom drag selection, not native long-press', () {
    expect(document, contains('touch-action:pan-y'));
    expect(document, contains('-webkit-user-select:none'));
    expect(document, contains('__touitsuClearSelection'));
    expect(document, contains('rangeBetween'));
    expect(document, contains('characterRangeAtPoint'));
    expect(document, contains('selHoldMs=100'));
    expect(document, contains('host=flutter'));
    expect(document, contains('__touitsuBeginAt'));
    expect(document, contains('if(selHostManaged) return;'));
    expect(document, contains('Math.abs(dx)>20'));
    expect(document, contains('touitsu-selecting'));
    expect(document, contains('data-touitsu-selection'));
    expect(document, contains('contextmenu'));
    expect(document.contains('selectionchange'), isFalse);
    expect(document.contains('600);'), isFalse);
    expect(document.contains('getSelection'), isFalse);
  });

  test('selection touchmove is non-passive so it can own the gesture', () {
    expect(document, contains("}, {passive:false});"));
    expect(document, contains('if(e.cancelable) e.preventDefault();'));
    expect(document, contains('reportRange(finished);'));
  });

  test('CSP still only admits the bridge nonce', () {
    expect(document, contains("script-src 'nonce-nonce42'"));
    expect(document.contains("script-src 'unsafe-inline'"), isFalse);
  });
}
