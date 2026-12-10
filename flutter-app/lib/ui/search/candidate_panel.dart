import 'package:flutter/material.dart';

import '../../core/models/search_models.dart';
import '../theme/tokens.dart';

String suggestKindLabel(SuggestKind kind) => switch (kind) {
  SuggestKind.exact => '精确',
  SuggestKind.reading => '读音',
  SuggestKind.deinflect => '活用还原',
  SuggestKind.prefix => '前方匹配',
};

class CandidatePanel extends StatelessWidget {
  const CandidatePanel({
    super.key,
    required this.items,
    required this.onPick,
    this.maxHeight = 280,
    this.expanded = true,
    this.onToggle,
  });

  final List<SuggestItem> items;
  final ValueChanged<SuggestItem> onPick;
  final double maxHeight;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: expanded ? items.length + 1 : 1,
        separatorBuilder: (_, _) =>
            Divider(height: 1, color: palette.border.withValues(alpha: 0.5)),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: EdgeInsets.fromLTRB(12, expanded ? 8 : 2, 4, 2),
              child: Row(
                children: [
                  Text(
                    '候选词',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${items.length}',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  if (onToggle != null)
                    TextButton(
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: WidgetStatePropertyAll(Size(40, 28)),
                      ),
                      onPressed: onToggle,
                      child: Text(expanded ? '收起' : '展开'),
                    ),
                ],
              ),
            );
          }
          final item = items[index - 1];
          return InkWell(
            onTap: () => onPick(item),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      suggestKindLabel(item.kind),
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.textSecondary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (item.trace.isNotEmpty)
                    Flexible(
                      child: Text(
                        item.trace.last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  Text(
                    item.coverage > 0
                        ? '${item.coverage}/${item.totalDictionaries} 部收录'
                        : item.dictCount > 1
                        ? '${item.dictCount} 部'
                        : item.dictName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
