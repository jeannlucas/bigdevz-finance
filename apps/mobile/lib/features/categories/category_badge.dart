import 'package:flutter/material.dart';

import '../../core/text_formatters.dart';
import '../../ui/app_tokens.dart';
import 'category.dart';
import 'category_style_catalog.dart';

/// Badge visual para exibição elegante de categoria financeira.
class CategoryBadge extends StatelessWidget {
  const CategoryBadge({
    super.key,
    required this.category,
    this.compact = false,
    this.showFullPath = false,
  });

  final Category category;
  final bool compact;
  final bool showFullPath;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final catColor = category.colorValue;
    final symbolColor = CategoryStyleCatalog.symbolColor(
      catColor,
      theme.brightness,
    );
    final displayName = showFullPath ? category.fullName : category.name;

    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: catColor.withValues(alpha: isDark ? 0.22 : 0.12),
          borderRadius: BorderRadius.circular(AppTokens.r8),
          border: Border.all(
            color: catColor.withValues(alpha: isDark ? 0.45 : 0.28),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(category.iconData, size: 13, color: symbolColor),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                toFinancialUpper(displayName),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: catColor.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(AppTokens.r10),
        border: Border.all(
          color: catColor.withValues(alpha: isDark ? 0.40 : 0.25),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: catColor.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(category.iconData, size: 18, color: symbolColor),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              toFinancialUpper(displayName),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : theme.colorScheme.onSurface,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
