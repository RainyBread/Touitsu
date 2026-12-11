import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
  });

  final String url;
  final double maxHeight;
  final ValueChanged<EntrySelection>? onSelection;
  final ValueChanged<String>? onEntry;
  final VoidCallback? onScroll;

  @override
  State<EntryWebView> createState() => _EntryWebViewState();
}

class _EntryWebViewState extends State<EntryWebView> {
  late final WebViewController _controller;
  final GlobalKey _viewKey = GlobalKey();
  double _height = 180;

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
  }

  void _onBridgeMessage(JavaScriptMessage message) {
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
          final clamped = measured.clamp(120.0, widget.maxHeight);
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
      height: _height.clamp(120.0, widget.maxHeight),
      child: WebViewWidget(controller: _controller),
    );
  }
}
