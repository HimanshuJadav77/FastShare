import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:fastshare/ui/theme/app_theme.dart';

/// Floating Glassmorphic App Bar used across screens.
/// Features a 16px backdrop blur, hairline border, and compact pill structure.
/// Back button is removed from all screens per design requirements.
/// Title font size is standardized to 20 across all screens.
class FsAppBar extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? leading;
  final Widget? trailing;
  final double? titleFontSize;

  const FsAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.leading,
    this.trailing,
    this.titleFontSize,
  });

  @override
  Widget build(BuildContext context) {
    final ext = context.appColors;
    final hasSubtitleWidget = subtitleWidget != null;
    final double barHeight = hasSubtitleWidget ? 70.0 : 56.0;
    final effectiveTitleFontSize = titleFontSize ?? 20.0;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: RepaintBoundary(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(hasSubtitleWidget ? 24 : 100),
              child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                height: barHeight,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xCC101014),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: ext.surfaceBorder,
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    if (leading != null) ...[
                      leading!,
                      const SizedBox(width: 10),
                    ] else
                      const SizedBox(width: 4),

                    Expanded(
                      child: subtitleWidget != null
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  style: TextStyle(
                                    fontSize: effectiveTitleFontSize,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    color: Colors.white,
                                    height: 1.15,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 1),
                                subtitleWidget!,
                              ],
                            )
                          : subtitle != null
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      title,
                                      style: TextStyle(
                                        fontSize: effectiveTitleFontSize,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.4,
                                        color: Colors.white,
                                        height: 1.15,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      subtitle!,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: ext.textMuted,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                )
                              : Text(
                                  title,
                                  style: TextStyle(
                                    fontSize: effectiveTitleFontSize,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    color: Colors.white,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                    ),

                    if (trailing != null) ...[
                      trailing!,
                      const SizedBox(width: 4),
                    ] else
                      const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

  static double bodyTopPadding(BuildContext context) {
    return MediaQuery.paddingOf(context).top + 76;
  }
}
