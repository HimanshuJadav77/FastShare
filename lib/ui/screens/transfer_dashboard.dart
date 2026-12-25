import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:fastshare/core/networking/app_connection.dart' as app;
import 'package:fastshare/core/transfer/transfer_queue.dart';
import 'package:fastshare/core/transfer/file_transfer_service.dart';
import 'package:fastshare/core/networking/dialog_manager.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/ui/adaptive/adaptive_file_picker.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';
import 'package:fastshare/ui/widgets/fs_app_bar.dart';
import 'package:fastshare/ui/widgets/shared/confirm_disconnect_dialog.dart';
import 'package:fastshare/ui/widgets/shared/section_header.dart';
import 'package:fastshare/ui/widgets/transfer/transfer_card.dart';
import 'package:fastshare/ui/widgets/transfer/transfer_filter_chips.dart';
import 'package:fastshare/ui/widgets/transfer/transfer_summary_header.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/theme/app_animations.dart';

class TransferDashboard extends ConsumerStatefulWidget {
  const TransferDashboard({super.key});

  @override
  ConsumerState<TransferDashboard> createState() => _TransferDashboardState();
}

class _TransferDashboardState extends ConsumerState<TransferDashboard>
    with AutomaticKeepAliveClientMixin {
  late final app.AppConnection _conn;
  late final FileTransferService _ft;
  bool _isPicking = false;
  bool _isDraggingOver = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _conn = ref.read(appConnectionProvider);
    _ft = FileTransferService();
  }

  Future<void> _enqueueFilePaths(List<String> paths) async {
    if (paths.isEmpty) return;
    if (!_conn.isConnected) {
      context.showAppSnackBar('Connect To A Device To Send Files', isError: true);
      return;
    }
    final result = await ref.read(sendFilesUseCaseProvider).call(paths);
    if (!mounted) return;
    result.when(
      success: (count) {
        context.showAppSnackBar(
          'Sending $count ${count == 1 ? "File" : "Files"}',
        );
      },
      error: (f) => context.showAppSnackBar(f.message, isError: true),
    );
  }

  Future<void> _pickFiles() async {
    if (_isPicking) return;
    _isPicking = true;
    try {
      final paths = await AdaptiveFilePicker.pickFiles(context);
      if (paths != null) _enqueueFilePaths(paths);
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final conn = ref.watch(appConnectionProvider);
    final ext = context.appColors;
    final queueState = ref.watch(transferQueueProvider);
    final currentFilter = ref.watch(transferFilterProvider);

    final activeQueue = queueState
        .where(
          (i) =>
              i.status == TransferItemStatus.transferring ||
              i.status == TransferItemStatus.stalled ||
              i.status == TransferItemStatus.recovering ||
              i.status == TransferItemStatus.waiting ||
              i.status == TransferItemStatus.paused ||
              i.status == TransferItemStatus.failed,
        )
        .toList();

    final completedQueue = queueState
        .where((i) => i.status == TransferItemStatus.completed)
        .toList();

    final recentCompleted = completedQueue.reversed.take(5).toList();

    final isDesktop = MediaQuery.sizeOf(context).width >= 750;

    Widget content = Scaffold(
      extendBodyBehindAppBar: true,
      // Desktop SPA: No bottom-right FAB on desktop (actions are in the sidebar panel)
      floatingActionButton: (conn.isConnected && !isDesktop)
          ? Padding(
              padding: const EdgeInsets.only(bottom: 78),
              child: FloatingActionButton.extended(
                backgroundColor: ext.primaryOrange,
                foregroundColor: Colors.white,
                elevation: 6,
                icon: const Icon(Icons.add_rounded, size: 22),
                label: const Text(
                  'Add Files',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                onPressed: _pickFiles,
              ),
            )
          : null,
      body: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isDesktopWide = constraints.maxWidth > 750;
                if (isDesktopWide) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Desktop Sidebar / Left Control Panel
                        SizedBox(
                          width: 320,
                          child: Column(
                            children: [
                              SizedBox(
                                height: FsAppBar.bodyTopPadding(context),
                              ),
                              TransferSummaryHeader(ext: ext),
                              const SizedBox(height: 20),
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF111115),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: const Color(0x1AFFFFFF),
                                    width: 0.8,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.file_upload_outlined,
                                          color: ext.primaryOrange,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 8),
                                        const Text(
                                          'Send Files',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Drop Files Or Select Below',
                                      style: TextStyle(
                                        color: ext.textMuted,
                                        fontSize: 12,
                                        height: 1.4,
                                      ),
                                    ),
                                    if (conn.isConnected) ...[
                                      const SizedBox(height: 16),
                                      SizedBox(
                                        width: double.infinity,
                                        child: ElevatedButton.icon(
                                          onPressed: _pickFiles,
                                          icon: const Icon(
                                            Icons.add_rounded,
                                            size: 18,
                                          ),
                                          label: const Text(
                                            'Add Files',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: ext.primaryOrange,
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        // Right Main Content Panel (Filter & Transfer List)
                        Expanded(
                          child: Column(
                            children: [
                              SizedBox(
                                height: FsAppBar.bodyTopPadding(context),
                              ),
                              TransferFilterChips(ext: ext),
                              const SizedBox(height: 12),
                              Expanded(
                                child: _buildTransferList(
                                  context,
                                  ext,
                                  currentFilter,
                                  activeQueue,
                                  completedQueue,
                                  recentCompleted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 800),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      children: [
                        SizedBox(height: FsAppBar.bodyTopPadding(context)),
                        TransferSummaryHeader(ext: ext),
                        const SizedBox(height: 20),
                        TransferFilterChips(ext: ext),
                        const SizedBox(height: 12),
                        Expanded(
                          child: _buildTransferList(
                            context,
                            ext,
                            currentFilter,
                            activeQueue,
                            completedQueue,
                            recentCompleted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          FsAppBar(
            title: 'Transfer',
            titleFontSize: 20,
            trailing: conn.isConnected
                ? AppAnimations.scaleOnTap(
                    onTap: _confirmDisconnect,
                    child: Container(
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: ext.danger.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.power_settings_new_rounded,
                        color: ext.danger,
                        size: 18,
                      ),
                    ),
                  )
                : AppAnimations.scaleOnTap(
                    onTap: () {
                      ref.read(navigationIndexProvider.notifier).setIndex(0);
                    },
                    child: Container(
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: ext.primaryOrange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: ext.primaryOrange.withValues(alpha: 0.3),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.radar_rounded,
                            color: ext.primaryOrange,
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Radar',
                            style: TextStyle(
                              color: ext.primaryOrange,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );

    final pageContent = Stack(
      children: [
        content,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_isDraggingOver,
            child: AnimatedOpacity(
              opacity: _isDraggingOver ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: Container(
                color: Theme.of(context).primaryColor.withValues(alpha: 0.88),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.file_download_rounded,
                        size: 80,
                        color: Colors.white,
                      ),
                      SizedBox(height: 16),
                      Text(
                        'Drop Files Here',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      return DropRegion(
        formats: const [
          Formats.fileUri,
          Formats.plainText,
        ],
        hitTestBehavior: HitTestBehavior.opaque,
        onDropOver: (DropOverEvent event) {
          return DropOperation.copy;
        },
        onDropEnter: (_) => setState(() => _isDraggingOver = true),
        onDropLeave: (_) => setState(() => _isDraggingOver = false),
        onDropEnded: (_) => setState(() => _isDraggingOver = false),
        onPerformDrop: (PerformDropEvent event) async {
          setState(() => _isDraggingOver = false);
          final paths = <String>[];
          for (final item in event.session.items) {
            final reader = item.dataReader;
            if (reader == null) continue;
            if (reader.canProvide(Formats.fileUri)) {
              final completer = Completer<Uri?>();
              final progress = reader.getValue<Uri>(
                Formats.fileUri,
                (uri) {
                  if (!completer.isCompleted) completer.complete(uri);
                },
                onError: (_) {
                  if (!completer.isCompleted) completer.complete(null);
                },
              );
              if (progress == null && !completer.isCompleted) {
                completer.complete(null);
              }
              final uri = await completer.future.timeout(
                const Duration(seconds: 4),
                onTimeout: () => null,
              );
              if (uri != null) {
                try {
                  final p = uri.toFilePath();
                  if (p.trim().isNotEmpty) paths.add(p);
                } catch (_) {
                  final p = uri.path;
                  if (p.trim().isNotEmpty) paths.add(p);
                }
              }
            } else if (reader.canProvide(Formats.plainText)) {
              final completer = Completer<String?>();
              final progress = reader.getValue<String>(
                Formats.plainText,
                (text) {
                  if (!completer.isCompleted) completer.complete(text);
                },
                onError: (_) {
                  if (!completer.isCompleted) completer.complete(null);
                },
              );
              if (progress == null && !completer.isCompleted) {
                completer.complete(null);
              }
              final text = await completer.future.timeout(
                const Duration(seconds: 4),
                onTimeout: () => null,
              );
              if (text != null && text.trim().isNotEmpty) {
                final clean = text.trim().replaceAll('"', '');
                if (File(clean).existsSync() || Directory(clean).existsSync()) {
                  paths.add(clean);
                }
              }
            }
          }
          if (paths.isNotEmpty) {
            _enqueueFilePaths(paths);
          }
        },
        child: pageContent,
      );
    }

    return pageContent;
  }

  Widget _buildTransferList(
    BuildContext context,
    AppThemeExtension ext,
    TransferFilter filter,
    List<TransferItem> activeQueue,
    List<TransferItem> completedQueue,
    List<TransferItem> recentCompleted,
  ) {
    if (filter == TransferFilter.pending) {
      if (activeQueue.isEmpty) {
        return _buildEmptyState(ext, 'No Pending Transfers');
      }
      return ListView.separated(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.only(bottom: 120),
        itemCount: activeQueue.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _buildCard(activeQueue[i], ext, i),
      );
    }

    if (filter == TransferFilter.completed) {
      if (completedQueue.isEmpty) {
        return _buildEmptyState(ext, 'No Completed Transfers');
      }
      return ListView.separated(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.only(bottom: 120),
        itemCount: completedQueue.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _buildCard(completedQueue[i], ext, i),
      );
    }

    if (filter == TransferFilter.cancelled) {
      final cancelled = activeQueue
          .where((i) => i.status == TransferItemStatus.failed || i.isCancelled)
          .toList();
      if (cancelled.isEmpty) {
        return _buildEmptyState(ext, 'No Cancelled Transfers');
      }
      return ListView.separated(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.only(bottom: 120),
        itemCount: cancelled.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _buildCard(cancelled[i], ext, i),
      );
    }

    // Default: TransferFilter.all (Sectioned Active Queue + Recent Completed)
    if (activeQueue.isEmpty && completedQueue.isEmpty) {
      return _buildEmptyState(ext, 'No Active Transfers');
    }

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        if (activeQueue.isNotEmpty) ...[
          SectionHeader(title: 'Active (${activeQueue.length})'),
          const SizedBox(height: 8),
          ...activeQueue.asMap().entries.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCard(e.value, ext, e.key),
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (recentCompleted.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SectionHeader(
                title: 'Completed (${recentCompleted.length})',
              ),
              TextButton(
                onPressed: () =>
                    ref.read(transferQueueProvider.notifier).clearCompleted(),
                child: Text(
                  'Clear',
                  style: TextStyle(
                    color: ext.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...recentCompleted.asMap().entries.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildCard(e.value, ext, e.key),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCard(TransferItem item, AppThemeExtension ext, int index) {
    return TransferCard(
      item: item,
      ext: ext,
      index: index,
      onPause: () => _pauseOrResume(item),
      onCancel: () => _cancel(item),
      onResume: () => _resume(item),
      onRetry: () => _retry(item),
      onRemove: () => _remove(item),
    );
  }

  void _pauseOrResume(TransferItem item) {
    if (item.direction == TransferDirection.sending) {
      if (item.isPaused) {
        _ft.resumeSender(item.id);
        _conn.sendTransferControl('RESUME_TRANSFER', item.id);
      } else {
        _ft.pauseSender(item.id);
        _conn.sendTransferControl('PAUSE_TRANSFER', item.id);
      }
    } else {
      final q = ref.read(transferQueueProvider.notifier);
      if (item.isPaused) {
        q.resumeItem(item.id);
        _conn.sendTransferControl('RESUME_TRANSFER', item.id);
      } else {
        q.pauseItem(item.id);
        _conn.sendTransferControl('PAUSE_TRANSFER', item.id);
      }
    }
  }

  void _cancel(TransferItem item) {
    DialogManager().showAppDialog(
      context: context,
      tag: 'cancel_transfer',
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Cancel Transfer?',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Cancel "${item.fileName}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Keep',
              style: TextStyle(color: Theme.of(context).primaryColor),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _ft.cancelTransfer(item.id);
              _conn.sendTransferControl('CANCEL_TRANSFER', item.id);
              ref.read(transferQueueProvider.notifier).cancelItem(item.id);
            },
            child: const Text(
              'Cancel Transfer',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  void _resume(TransferItem item) {
    ref.read(transferQueueProvider.notifier).queueForResume(item.id);
    if (item.direction == TransferDirection.sending) {
      _ft.setPeerIp(_conn.connectedDevice!.ip);
      _ft.processQueue();
    }
  }

  void _retry(TransferItem item) {
    if (item.status == TransferItemStatus.stalled) {
      if (item.direction == TransferDirection.sending) {
        if (_conn.connectedDevice != null) {
          _ft.setPeerIp(_conn.connectedDevice!.ip);
        }
        _ft.sessionToken = _conn.sessionToken;
        _ft.forceRetrySender(item.id);
        _conn.sendTransferControl('RESET_FILE', item.id);
        _conn.sendTransferControl('RETRY_TRANSFER', item.id);
      } else {
        _ft.resetReceiverForRetry(item.id);
        _conn.sendTransferControl('REQUEST_RETRY', item.id);
      }
      return;
    }

    DialogManager().showAppDialog(
      context: context,
      tag: 'retry_transfer',
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Retry Transfer?',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Retry "${item.fileName}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: TextStyle(color: context.appColors.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (item.direction == TransferDirection.sending) {
                if (_conn.connectedDevice != null) {
                  _ft.setPeerIp(_conn.connectedDevice!.ip);
                }
                _ft.sessionToken = _conn.sessionToken;
                _ft.forceRetrySender(item.id);
                _conn.sendTransferControl('RETRY_TRANSFER', item.id);
              } else {
                _ft.resetReceiverForRetry(item.id);
                _conn.sendTransferControl('REQUEST_RETRY', item.id);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).primaryColor,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Retry',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  void _remove(TransferItem item) {
    DialogManager().showAppDialog(
      context: context,
      tag: 'remove_transfer',
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Remove Transfer?',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text('Remove "${item.fileName}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Keep',
              style: TextStyle(color: Theme.of(context).primaryColor),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(transferQueueProvider.notifier).removeItem(item.id);
            },
            child: const Text(
              'Remove',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(AppThemeExtension ext, [String? title]) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.auto_awesome_motion_rounded,
          size: 80,
          color: Theme.of(context).primaryColor.withValues(alpha: 0.15),
        ),
        const SizedBox(height: 24),
        Text(
          title ?? 'No Active Transfers',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          Platform.isWindows || Platform.isMacOS || Platform.isLinux
              ? 'Drop Files Or Click Send'
              : 'Select Files Below',
          style: TextStyle(color: ext.textMuted),
        ),
      ],
    ),
  );

  void _confirmDisconnect() {
    ConfirmDisconnectDialog.show(
      context,
      deviceName: _conn.connectedDevice?.deviceName,
      onDisconnect: () {
        _conn.disconnect();
      },
    );
  }
}
