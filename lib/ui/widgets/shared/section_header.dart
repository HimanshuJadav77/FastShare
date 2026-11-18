import 'package:flutter/material.dart';
import 'package:fastshare/ui/theme/app_theme.dart';

/// Standardized Title Case section header used across all screens.
/// Enforces consistent typography, letter spacing, and semantic hierarchy.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    final ext = context.appColors;

    final headerText = Text(
      title,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        color: ext.textMuted,
      ),
    );

    if (trailing == null) {
      return Padding(
        padding: padding,
        child: headerText,
      );
    }

    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          headerText,
          trailing!,
        ],
      ),
    );
  }
}

