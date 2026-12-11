import 'dart:convert';

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../selection/selection_controller.dart';

class EntrySelection {
  const EntrySelection(this.text, this.rect);
  final String text;
  final Rect rect;
}

/// One dictionary entry rendered inside an isolated WebView. The page is
/// served by the in-app loopback content server; the JS channel reports
/// height, selections, entry-link clicks and scroll events.
class EntryWebView extends StatefulWidget {
  const EntryWebView({
    super.key,
    required this.url,
    required this.maxHeight,
    this.onSelection,
    this.onEntry,
    this.onScroll,
    this.onContentHeight,
    this.selectionController,
  });

  final String url;
  final double maxHeight;
  final ValueChanged<EntrySelection>? onSelection;
  final ValueChanged<String>? onEntry;
  final VoidCallback? onScroll;

  /// Reports the full document height so the card can offer an “展开全文”
  /// action instead of leaving the tail unreachable behind a capped WebView.
  final ValueChanged<double>? onContentHeight;

  /// Lets the WebView clear its painted selection overlay when the Flutter
  /// bubble is dismissed.
  final SelectionController? selectionController;

  @override
  State<EntryWebView> createState() => _EntryWebViewState();
}

class _EntryWebViewState extends State<EntryWebView> {
  late final WebViewController _controller;
  final GlobalKey _viewKey = GlobalKey();
  double _height = 180;
  double _fullHeight = 180;

  /// PlatformView buffers pointer events until a recognizer wins its arena.
  /// With an empty set, a stationary hold is only flushed at pointer-up, so
  /// the JS 100ms timer can never run during the hold. This recognizer wins at
  /// 100ms and tells the bridge where the finger is; the tap recognizer keeps
  /// links working.
  late final Set<Factory<OneSequenceGestureRecognizer>> _gestureRecognizers;

  void _onHostLongPressStart(LongPressStartDetails details) {
    final box = _viewKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(details.globalPosition);
    _controller.runJavaScript(
      'window.__touitsuBeginAt && '
      'window.__touitsuBeginAt(${local.dx.toStringAsFixed(1)},'
      '${local.dy.toStringAsFixed(1)});',
    );
  }

  @override
  void initState() {
    super.initState();
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (uri.host == '127.0.0.1' || uri.host == 'localhost') {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..addJavaScriptChannel(
        'TouitsuBridge',
        onMessageReceived: _onBridgeMessage,
      )
      ..loadRequest(Uri.parse(widget.url));
    _controller = controller;
    _gestureRecognizers = <Factory<OneSequenceGestureRecognizer>>{
      Factory<OneSequenceGestureRecognizer>(() {
        final recognizer = LongPressGestureRecognizer(
          duration: const Duration(milliseconds: 100),
        );
        recognizer.onLongPressStart = _onHostLongPressStart;
        return recognizer;
      }),
      Factory<OneSequenceGestureRecognizer>(TapGestureRecognizer.new),
    };
    _hadSelection = widget.selectionController?.visible ?? false;
    widget.selectionController?.addListener(_onSelectionChanged);
  }

  bool _hadSelection = false;

  void _onSelectionChanged() {
    if (!mounted) return;
    final controller = widget.selectionController;
    final visible = controller?.visible ?? false;
    if (_hadSelection && !visible) {
      _controller.runJavaScript(
        'window.__touitsuClearSelection && window.__touitsuClearSelection();',
      );
    }
    _hadSelection = visible;
  }

  @override
  void didUpdateWidget(EntryWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionController != widget.selectionController) {
      oldWidget.selectionController?.removeListener(_onSelectionChanged);
      _hadSelection = widget.selectionController?.visible ?? false;
      widget.selectionController?.addListener(_onSelectionChanged);
    }
    if (oldWidget.maxHeight != widget.maxHeight) {
      _height = _fullHeight.clamp(120.0, widget.maxHeight).toDouble();
    }
    // A tag/scope switch can reuse the same card slot with a different entry.
    // Without an explicit reload the WebView kept the previous definition
    // until the whole page was rebuilt.
    if (oldWidget.url != widget.url) {
      _height = 180;
      _fullHeight = 180;
      _controller.loadRequest(Uri.parse(widget.url));
    }
  }

  @override
  void dispose() {
    widget.selectionController?.removeListener(_onSelectionChanged);
    super.dispose();
  }

  void _onBridgeMessage(JavaScriptMessage message) {
    if (!mounted) return;
    Object? decoded;
    try {
      decoded = jsonDecode(message.message);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    switch (decoded['type']) {
      case 'measure':
        final measured = (decoded['height'] as num?)?.toDouble();
        if (measured != null && mounted) {
          _fullHeight = measured;
          widget.onContentHeight?.call(measured);
          final clamped = measured.clamp(120.0, widget.maxHeight).toDouble();
          if ((clamped - _height).abs() > 2) {
            setState(() => _height = clamped);
          }
        }
      case 'selection':
        final text = decoded['text'];
        final rawRect = decoded['rect'];
        if (text is! String || text.trim().isEmpty) return;
        Rect rect = Rect.zero;
        final box = _viewKey.currentContext?.findRenderObject() as RenderBox?;
        final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
        if (rawRect is Map) {
          final left = (rawRect['left'] as num?)?.toDouble() ?? 0;
          final top = (rawRect['top'] as num?)?.toDouble() ?? 0;
          final width = (rawRect['width'] as num?)?.toDouble() ?? 0;
          final height = (rawRect['height'] as num?)?.toDouble() ?? 0;
          rect = Rect.fromLTWH(
            origin.dx + left,
            origin.dy + top,
            width,
            height,
          );
        } else {
          rect = Rect.fromLTWH(origin.dx, origin.dy + 24, 1, 1);
        }
        widget.onSelection?.call(EntrySelection(text, rect));
      case 'entry':
        final word = decoded['word'];
        if (word is String && word.trim().isNotEmpty) {
          widget.onEntry?.call(word.trim());
        }
      case 'scroll':
        widget.onScroll?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: _viewKey,
      height: _height.clamp(120.0, widget.maxHeight).toDouble(),
      child: WebViewWidget(
        controller: _controller,
        gestureRecognizers: _gestureRecognizers,
      ),
    );
  }
}
