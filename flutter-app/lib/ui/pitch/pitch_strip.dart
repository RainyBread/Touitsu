import 'package:flutter/material.dart';

import '../../core/models/morpheme.dart';
import '../../core/pitch/pitch_engine.dart';
import '../../state/app_state.dart';
import '../theme/tokens.dart';

/// Query-word pitch contour strip, mirroring the desktop `#pitch-strip`:
/// mora cells with H/L height, a blue top border for high morae, a red right
/// border on the accent nucleus, and `surface・type型 [n]` metadata.
class PitchStrip extends StatefulWidget {
  const PitchStrip({
    super.key,
    required this.app,
    required this.query,
  });

  final AppState app;
  final String query;

  @override
  State<PitchStrip> createState() => _PitchStripState();
}

class _PitchStripState extends State<PitchStrip> {
  List<Morpheme>? _tokens;
  String? _loadedQuery;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load(widget.query);
  }

  @override
  void didUpdateWidget(PitchStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) _load(widget.query);
  }

  Future<void> _load(String query) async {
    final q = query.trim();
    final seq = ++_seq;
    if (q.isEmpty) {
      if (mounted) {
        setState(() {
          _tokens = null;
          _loadedQuery = q;
        });
      }
      return;
    }
    final mecab = widget.app.mecab;
    if (mecab == null) {
      if (mounted) setState(() => _tokens = null);
      return;
    }
    List<Morpheme> tokens;
    try {
      tokens = await mecab.tokenize(q);
    } catch (_) {
      tokens = const [];
    }
    if (!mounted || seq != _seq) return;
    setState(() {
      _tokens = tokens;
      _loadedQuery = q;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final tokens = _tokens;
    if (tokens == null || _loadedQuery != widget.query.trim()) {
      return const SizedBox.shrink();
    }
    final usable = [
      for (final token in tokens)
        if (token.nucleus != null && (token.pron ?? '').isNotEmpty) token,
    ];
    if (usable.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < usable.length; i++) ...[
              if (i > 0) const SizedBox(width: 20),
              _PitchWord(morpheme: usable[i], palette: palette),
            ],
          ],
        ),
      ),
    );
  }
}

class _PitchWord extends StatelessWidget {
  const _PitchWord({required this.morpheme, required this.palette});

  final Morpheme morpheme;
  final TouitsuPalette palette;

  @override
  Widget build(BuildContext context) {
    final morae = splitMorae(morpheme.pron);
    final nucleus = morpheme.nucleus;
    final pattern = pitchPattern(morae.length, nucleus);
    final label = typeLabel(morae.length, nucleus);
    final accent = morpheme.accent ?? '$nucleus';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 38,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < morae.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Transform.translate(
                    offset: Offset(0, pattern.length > i && pattern[i] == 'H' ? -8 : 0),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 26),
                      height: 26,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: palette.surface,
                        border: Border(
                          top: BorderSide(
                            color: pattern.length > i && pattern[i] == 'H'
                                ? TouitsuTokens.brand
                                : palette.border,
                            width: pattern.length > i && pattern[i] == 'H' ? 2 : 1,
                          ),
                          left: BorderSide(color: palette.border),
                          bottom: BorderSide(color: palette.border),
                          right: BorderSide(
                            color: nucleus != null && nucleus > 0 && i == nucleus - 1
                                ? TouitsuTokens.danger
                                : palette.border,
                            width: nucleus != null &&
                                    nucleus > 0 &&
                                    i == nucleus - 1
                                ? 2
                                : 1,
                          ),
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        morae[i],
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${morpheme.surface}・$label型 [$accent]',
          style: TextStyle(fontSize: 11, color: palette.textSecondary),
        ),
      ],
    );
  }
}
