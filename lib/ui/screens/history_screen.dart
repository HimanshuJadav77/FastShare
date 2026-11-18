import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/theme/app_animations.dart';
import 'package:fastshare/ui/widgets/fs_app_bar.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final history = ref.watch(transferHistoryProvider);
    final ext = context.appColors;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: history.isEmpty
                    ? _buildEmptyState(context, ext)
                    : ListView.separated(
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: const EdgeInsets.fromLTRB(20, 76, 20, 40),
                        itemCount: history.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) => _buildHistoryCard(
                          context,
                          ref,
                          history[index],
                          ext,
                        ),
                      ),
              ),
            ),
          ),
          FsAppBar(
            title: 'History',
            titleFontSize: 20,
            trailing: history.isNotEmpty
                ? TextButton(
                    onPressed: () => _confirmClear(context, ref, ext),
                    child: Text(
                      'Clear',
                      style: TextStyle(
                        color: ext.danger,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryCard(
    BuildContext context,
    WidgetRef ref,
    TransferRecord record,
    AppThemeExtension ext,
  ) {
    final isSending = record.direction == 'sent';
    final hasFile =
        record.filePath != null && File(record.filePath!).existsSync();

    return AppAnimations.scaleOnTap(
      onTap: () async {
        if (hasFile) {
          await OpenFilex.open(record.filePath!);
        } else {
          context.showAppSnackBar('File Not Found', isError: true);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: ext.cardBackground,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: ext.surfaceBorder, width: 0.8),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: (isSending ? ext.primaryOrange : ext.success).withValues(
                  alpha: 0.12,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isSending ? Icons.upload_rounded : Icons.download_rounded,
                color: isSending ? ext.primaryOrange : ext.success,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${record.deviceName} • ${record.fileSizeFormatted}',
                    style: TextStyle(
                      color: ext.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(
                Icons.delete_outline_rounded,
                color: ext.textMuted,
                size: 18,
              ),
              tooltip: 'Delete Record',
              onPressed: () => ref
                  .read(deleteHistoryRecordUseCaseProvider)
                  .call(record),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, AppThemeExtension ext) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.history_toggle_off_rounded,
            size: 54,
            color: ext.textMuted.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          const Text(
            'No History',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'No Transferred Files',
            style: TextStyle(fontSize: 12, color: ext.textMuted),
          ),
        ],
      ),
    );
  }

  void _confirmClear(
    BuildContext context,
    WidgetRef ref,
    AppThemeExtension ext,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Clear History?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Clear Transfer Records? Saved Files Remain.',
          style: TextStyle(color: ext.textMuted, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: ext.textMuted)),
          ),
          TextButton(
            onPressed: () {
              ref.read(clearHistoryUseCaseProvider).call();
              Navigator.pop(ctx);
            },
            child: Text(
              'Clear All',
              style: TextStyle(color: ext.danger, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
