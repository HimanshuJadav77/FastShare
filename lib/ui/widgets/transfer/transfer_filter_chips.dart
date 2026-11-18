import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/ui/theme/app_animations.dart';
import 'package:fastshare/ui/theme/app_theme.dart';

/// Horizontal chip selector for filtering the active transfer queue
class TransferFilterChips extends ConsumerWidget {
  final AppThemeExtension ext;

  const TransferFilterChips({super.key, required this.ext});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(transferFilterProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          _chip(
            context,
            ref,
            'All',
            TransferFilter.all,
            Icons.layers_outlined,
            Icons.layers_rounded,
            current == TransferFilter.all,
          ),
          _chip(
            context,
            ref,
            'Pending',
            TransferFilter.pending,
            Icons.schedule_outlined,
            Icons.schedule_rounded,
            current == TransferFilter.pending,
          ),
          _chip(
            context,
            ref,
            'Received',
            TransferFilter.completed,
            Icons.check_circle_outline_rounded,
            Icons.check_circle_rounded,
            current == TransferFilter.completed,
          ),
          _chip(
            context,
            ref,
            'Cancelled',
            TransferFilter.cancelled,
            Icons.cancel_outlined,
            Icons.cancel_rounded,
            current == TransferFilter.cancelled,
          ),
        ],
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    WidgetRef ref,
    String label,
    TransferFilter filter,
    IconData icon,
    IconData selectedIcon,
    bool active,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: AppAnimations.scaleOnTap(
        onTap: () => ref.read(transferFilterProvider.notifier).setFilter(filter),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? Theme.of(context).primaryColor
                : ext.textMuted.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? selectedIcon : icon,
                size: 15,
                color: active ? Colors.white : ext.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: active ? Colors.white : ext.textMuted,
                  fontWeight: active ? FontWeight.bold : FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

