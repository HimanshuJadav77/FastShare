import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:uuid/uuid.dart';
import 'package:wifi_ftp/core/networking/app_connection.dart' as app;
import 'package:wifi_ftp/core/transfer/transfer_queue.dart';
import 'package:wifi_ftp/core/transfer/file_transfer_service.dart';
import 'package:wifi_ftp/core/transfer/transfer_telemetry.dart';
import 'package:wifi_ftp/core/networking/dialog_manager.dart';
import 'package:wifi_ftp/core/providers.dart';
import 'package:wifi_ftp/ui/adaptive/adaptive_file_picker.dart';
import 'package:wifi_ftp/ui/widgets/fs_app_bar.dart';
import 'package:wifi_ftp/ui/theme/app_theme.dart';
import 'package:wifi_ftp/ui/theme/app_animations.dart';

class TransferDashboard extends ConsumerStatefulWidget {
  const TransferDashboard({super.key});

  @override
  ConsumerState<TransferDashboard> createState() => _TransferDashboardState();
}

class _TransferDashboardState extends ConsumerState<TransferDashboard> {
  late final app.AppConnection _conn;
  late final FileTransferService _ft;
  bool _isPicking = false;
  bool _isDraggingOver = false;

  @override
  void initState() {
    super.initState();
    _conn = ref.read(appConnectionProvider);
    _ft = FileTransferService();
  }

  void _enqueueFilePaths(List<String> paths) {
    if (paths.isEmpty || !_conn.isConnected) return;
    final peerIp = _conn.connectedDevice?.ip;
    if (peerIp == null) return;

    _conn.setTransferring();
    final newItems = <TransferItem>[];
    final pathsList = paths.toList();
    for (int i = 0; i < pathsList.length; i++) {
      final p = pathsList[i];
      final f = File(p);
      if (!f.existsSync()) continue;
      newItems.add(TransferItem(
        id: const Uuid().v4(),
        fileName: p.split(Platform.pathSeparator).last,
        fileSize: f.lengthSync(),
        direction: TransferDirection.sending,
        status: TransferItemStatus.waiting,
        localFile: f,
        batchIndex: i + 1,
        batchTotal: pathsList.length,
      ));
    }
    if (newItems.isNotEmpty) {
      ref.read(transferQueueProvider.notifier).addItems(newItems);
      _ft.setPeerIp(peerIp);
      _conn.sendSessionFiles(newItems);
      _ft.processQueue();
    }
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
    final conn = ref.watch(appConnectionProvider);
    final ext = context.appColors;
    final queueState = ref.watch(transferQueueProvider);
    final currentFilter = ref.watch(transferFilterProvider);

    final activeQueue = queueState
        .where((i) =>
            i.status == TransferItemStatus.transferring ||
            i.status == TransferItemStatus.waiting ||
            i.status == TransferItemStatus.paused ||
            i.status == TransferItemStatus.failed)
        .toList();

    final completedQueue = queueState
        .where((i) => i.status == TransferItemStatus.completed)
        .toList();

    final recentCompleted = completedQueue.reversed.take(5).toList();

    Widget content = Scaffold(
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(builder: (context, constraints) {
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
                            SizedBox(height: FsAppBar.bodyTopPadding(context)),
                            _SummaryHeader(ext: ext),
                            const SizedBox(height: 20),
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: Theme.of(context).cardColor,
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: ext.antiGravityShadow,
                                border: Border.all(
                                  color: Theme.of(context).primaryColor.withValues(alpha: 0.15),
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.desktop_windows_rounded, color: Theme.of(context).primaryColor, size: 20),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Desktop Transfer Center',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: Theme.of(context).colorScheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    '• Drag & drop files anywhere onto this window\n'
                                    '• High-speed local network transfer\n'
                                    '• Single stream mode prevents Wi-Fi overload',
                                    style: TextStyle(color: ext.textMuted, fontSize: 12, height: 1.6),
                                  ),
                                  const SizedBox(height: 16),
                                  if (conn.isConnected)
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        onPressed: _pickFiles,
                                        icon: const Icon(Icons.add_rounded, size: 20),
                                        label: const Text('Add Files to Queue'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Theme.of(context).primaryColor,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(vertical: 14),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                        ),
                                      ),
                                    ),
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
                            SizedBox(height: FsAppBar.bodyTopPadding(context)),
                            _FilterChips(ext: ext),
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
                      _SummaryHeader(ext: ext),
                      const SizedBox(height: 20),
                      _FilterChips(ext: ext),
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
            }),
          ),

          if (conn.isConnected)
            Positioned(
              bottom: 30, left: 24, right: 24,
              child: AppAnimations.scaleOnTap(
                onTap: _pickFiles,
                child: Container(
                  height: 60,
                  decoration: BoxDecoration(
                    gradient: ext.primaryGradient,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [BoxShadow(
                      color: Theme.of(context).primaryColor.withValues(alpha: 0.3),
                      blurRadius: 20, offset: const Offset(0, 10),
                    )],
                  ),
                  child: const Center(
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.add_rounded, color: Colors.white, size: 24),
                      SizedBox(width: 8),
                      Text('Send Files', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
              ),
            ),

          FsAppBar(
            title: 'Transfer',
            subtitle: conn.isConnected ? 'Connected to ${conn.connectedDevice?.deviceName}' : 'Disconnected',
            onBack: () => Navigator.popUntil(context, (r) => r.isFirst),
            trailing: conn.isConnected
                ? AppAnimations.scaleOnTap(
                    onTap: _confirmDisconnect,
                    child: Container(
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: ext.danger.withValues(alpha: 0.15), shape: BoxShape.circle),
                      child: Icon(Icons.power_settings_new_rounded, color: ext.danger, size: 18),
                    ),
                  )
                : null,
          ),

          if (_isDraggingOver)
            Positioned.fill(
              child: Container(
                color: Theme.of(context).primaryColor.withValues(alpha: 0.85),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.file_download_rounded, size: 80, color: Colors.white),
                      SizedBox(height: 16),
                      Text('Drop files here to send', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      return DropTarget(
        onDragEntered: (_) => setState(() => _isDraggingOver = true),
        onDragExited: (_) => setState(() => _isDraggingOver = false),
        onDragDone: (details) {
          setState(() => _isDraggingOver = false);
          final paths = details.files.map((f) => f.path).toList();
          _enqueueFilePaths(paths);
        },
        child: content,
      );
    }

    return content;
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
      if (activeQueue.isEmpty) return _buildEmptyState(ext, 'No Pending Transfers');
      return ListView.separated(
        padding: const EdgeInsets.only(bottom: 120),
        itemCount: activeQueue.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _buildCard(activeQueue[i], ext, i),
      );
    }

    if (filter == TransferFilter.completed) {
      if (completedQueue.isEmpty) return _buildEmptyState(ext, 'No Completed Transfers');
      return ListView.separated(
        padding: const EdgeInsets.only(bottom: 120),
        itemCount: completedQueue.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) => _buildCard(completedQueue[i], ext, i),
      );
    }

    if (filter == TransferFilter.cancelled) {
      final cancelled = activeQueue.where((i) => i.status == TransferItemStatus.failed || i.isCancelled).toList();
      if (cancelled.isEmpty) return _buildEmptyState(ext, 'No Cancelled Transfers');
      return ListView.separated(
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
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        if (activeQueue.isNotEmpty) ...[
          _sectionHeader('ACTIVE & PENDING QUEUE (${activeQueue.length})', ext),
          const SizedBox(height: 8),
          ...activeQueue.asMap().entries.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildCard(e.value, ext, e.key),
              )),
          const SizedBox(height: 12),
        ],

        if (recentCompleted.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _sectionHeader('RECENT COMPLETED (${recentCompleted.length} of ${completedQueue.length})', ext),
              TextButton(
                onPressed: () => ref.read(transferQueueProvider.notifier).clearCompleted(),
                child: Text('Clear', style: TextStyle(color: ext.textMuted, fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...recentCompleted.asMap().entries.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildCard(e.value, ext, e.key),
              )),
        ],
      ],
    );
  }

  Widget _sectionHeader(String title, AppThemeExtension ext) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          title,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ext.textMuted, letterSpacing: 1.1),
        ),
      );

  Widget _buildCard(TransferItem item, AppThemeExtension ext, int index) {
    return _TransferCard(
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
        title: const Text('Cancel Transfer?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to cancel "${item.fileName}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Keep', style: TextStyle(color: Theme.of(context).primaryColor)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (item.direction == TransferDirection.sending) {
                _ft.cancelSender(item.id);
                _conn.sendTransferControl('CANCEL_TRANSFER', item.id);
              } else {
                _conn.sendTransferControl('CANCEL_TRANSFER', item.id);
                ref.read(transferQueueProvider.notifier).cancelItem(item.id);
              }
            },
            child: const Text('Cancel Transfer', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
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
    DialogManager().showAppDialog(
      context: context,
      tag: 'retry_transfer',
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Retry Transfer?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to retry sending "${item.fileName}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: context.appColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (item.direction == TransferDirection.sending) {
                if (_conn.connectedDevice != null) {
                  _ft.setPeerIp(_conn.connectedDevice!.ip);
                }
                _ft.forceRetrySender(item.id);
              } else {
                ref.read(transferQueueProvider.notifier).retryItem(item.id);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).primaryColor,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Retry Now', style: TextStyle(fontWeight: FontWeight.bold)),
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
        title: const Text('Remove from List?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Remove "${item.fileName}" from the transfer list?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Keep', style: TextStyle(color: Theme.of(context).primaryColor)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(transferQueueProvider.notifier).removeItem(item.id);
            },
            child: const Text('Remove', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(AppThemeExtension ext, [String? title]) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.auto_awesome_motion_rounded,
              size: 80, color: Theme.of(context).primaryColor.withValues(alpha: 0.15)),
          const SizedBox(height: 24),
          Text(title ?? 'No Active Transfers',
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w900,
                  color: Theme.of(context).colorScheme.onSurface)),
          const SizedBox(height: 8),
          Text(Platform.isWindows || Platform.isMacOS || Platform.isLinux
              ? 'Drag & drop files here or click "Send Files"'
              : 'Pick some files to get started',
              style: TextStyle(color: ext.textMuted)),
        ]),
      );

  void _confirmDisconnect() {
    final ext = context.appColors;
    DialogManager().showAppDialog(
      context: context,
      tag: 'end_session',
      builder: (ctx) => BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
        child: AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          title: Text('End Session?',
              style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white
                      : Colors.black,
                  letterSpacing: -0.5)),
          content: const Text(
              'This will stop all active transfers and disconnect the device.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Stay', style: TextStyle(fontWeight: FontWeight.w600))),
            ElevatedButton(
              onPressed: () {
                _conn.disconnect();
                Navigator.popUntil(context, (r) => r.isFirst);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: ext.danger,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Disconnect', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryHeader extends ConsumerWidget {
  final AppThemeExtension ext;
  const _SummaryHeader({required this.ext});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(transferQueueProvider);
    final notifier = ref.read(transferQueueProvider.notifier);

    final activeSending = notifier.activeSendingCount;
    final activeReceiving = notifier.activeReceivingCount;
    final waitingSending = q.where((i) => i.direction == TransferDirection.sending && i.status == TransferItemStatus.waiting).length;
    final waitingReceiving = q.where((i) => i.direction == TransferDirection.receiving && i.status == TransferItemStatus.waiting).length;
    final conn = ref.watch(appConnectionProvider);
    final totalActive = activeSending + activeReceiving;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(28),
        boxShadow: ext.antiGravityShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !conn.isConnected
                          ? 'Disconnected'
                          : (totalActive > 0 ? 'Active Transfers' : 'Transfer Session'),
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                        color: !conn.isConnected
                            ? ext.danger
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !conn.isConnected
                          ? 'Session ended. Reconnect devices to resume.'
                          : (q.isEmpty ? 'No transfers yet' : '${q.length} file${q.length != 1 ? 's' : ''} in session'),
                      style: TextStyle(color: ext.textMuted, fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              if (conn.isConnected && totalActive > 0) _AggregateSpeedBadge(ext: ext),
              if (!conn.isConnected)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: ext.danger.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.wifi_off_rounded, color: ext.danger, size: 14),
                      const SizedBox(width: 4),
                      Text('Offline', style: TextStyle(color: ext.danger, fontWeight: FontWeight.bold, fontSize: 12)),
                    ],
                  ),
                ),
            ],
          ),
          if (q.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _QueueLane(
                  icon: Icons.upload_rounded,
                  label: 'Sending',
                  active: activeSending,
                  waiting: waitingSending,
                  color: Theme.of(context).primaryColor,
                  ext: ext,
                )),
                const SizedBox(width: 12),
                Expanded(child: _QueueLane(
                  icon: Icons.download_rounded,
                  label: 'Receiving',
                  active: activeReceiving,
                  waiting: waitingReceiving,
                  color: ext.success,
                  ext: ext,
                )),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterChips extends ConsumerWidget {
  final AppThemeExtension ext;
  const _FilterChips({required this.ext});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(transferFilterProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _chip(ref, 'All', TransferFilter.all, current == TransferFilter.all),
          _chip(ref, 'Pending', TransferFilter.pending, current == TransferFilter.pending),
          _chip(ref, 'Received', TransferFilter.completed, current == TransferFilter.completed),
          _chip(ref, 'Cancelled', TransferFilter.cancelled, current == TransferFilter.cancelled),
        ],
      ),
    );
  }

  Widget _chip(WidgetRef ref, String label, TransferFilter filter, bool active) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: AppAnimations.scaleOnTap(
        onTap: () => ref.read(transferFilterProvider.notifier).setFilter(filter),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: active ? Theme.of(ref.context).primaryColor : ext.textMuted.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : ext.textMuted,
              fontWeight: active ? FontWeight.bold : FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueLane extends StatelessWidget {
  final IconData icon;
  final String label;
  final int active;
  final int waiting;
  final Color color;
  final AppThemeExtension ext;

  const _QueueLane({required this.icon, required this.label, required this.active, required this.waiting, required this.color, required this.ext});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800)),
                Text(
                  active > 0
                    ? '$active active${waiting > 0 ? ' • $waiting waiting' : ''}'
                    : waiting > 0 ? '$waiting waiting' : 'idle',
                  style: TextStyle(color: ext.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AggregateSpeedBadge extends StatefulWidget {
  final AppThemeExtension ext;
  const _AggregateSpeedBadge({required this.ext});

  @override
  State<_AggregateSpeedBadge> createState() => _AggregateSpeedBadgeState();
}

class _AggregateSpeedBadgeState extends State<_AggregateSpeedBadge>
    with SingleTickerProviderStateMixin {
  late AnimationController _glow;

  @override
  void initState() {
    super.initState();
    _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalMBs = FileTransferService()
        .telemetry
        .values
        .where((n) => n.value.state == TelemetryState.active)
        .fold<double>(0, (sum, n) => sum + n.value.speedMBs);

    return AnimatedBuilder(
      animation: _glow,
      builder: (_, __) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).primaryColor
                  .withValues(alpha: 0.2 * _glow.value),
              blurRadius: 15,
            ),
          ],
        ),
        child: Text(
          '${totalMBs.toStringAsFixed(1)} MB/s',
          style: TextStyle(
            color: Theme.of(context).primaryColor,
            fontWeight: FontWeight.w900,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _TransferCard extends StatelessWidget {
  final TransferItem item;
  final AppThemeExtension ext;
  final int index;
  final VoidCallback onPause;
  final VoidCallback onCancel;
  final VoidCallback onResume;
  final VoidCallback onRetry;
  final VoidCallback onRemove;

  const _TransferCard({
    required this.item,
    required this.ext,
    required this.index,
    required this.onPause,
    required this.onCancel,
    required this.onResume,
    required this.onRetry,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final isCompleted = item.status == TransferItemStatus.completed;
    final statusColor = switch (item.status) {
      TransferItemStatus.waiting => ext.textMuted,
      TransferItemStatus.transferring => Theme.of(context).primaryColor,
      TransferItemStatus.paused => ext.warning,
      TransferItemStatus.completed => ext.success,
      TransferItemStatus.failed => ext.danger,
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: ext.antiGravityShadow,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isCompleted
                      ? Icons.check_circle_rounded
                      : item.isPaused
                          ? Icons.pause_rounded
                          : Icons.insert_drive_file_rounded,
                  color: statusColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(item.fileName,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  letterSpacing: -0.3,
                                  color: Theme.of(context).colorScheme.onSurface),
                              overflow: TextOverflow.ellipsis),
                        ),
                        if (item.batchTotal > 1)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${item.batchIndex} of ${item.batchTotal}',
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.canResume
                          ? '${item.bytesTransferredFormatted} / ${item.fileSizeFormatted} • ${item.direction.name.toUpperCase()}'
                          : (item.batchTotal > 1 
                              ? '${item.batchIndex} of ${item.batchTotal} • ${item.fileSizeFormatted} • ${item.direction.name.toUpperCase()}'
                              : '${item.fileSizeFormatted} • ${item.direction.name.toUpperCase()}'),
                      style: TextStyle(
                          color: item.canResume ? Theme.of(context).primaryColor.withValues(alpha: 0.7) : ext.textMuted,
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (isCompleted)
                AppAnimations.scaleOnTap(
                  onTap: () => item.localFile != null ? OpenFilex.open(item.localFile!.path) : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: ext.success.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('Open',
                        style: TextStyle(
                            color: ext.success,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                  ),
                )
              else if (item.status == TransferItemStatus.failed)
                Row(children: [
                  AppAnimations.scaleOnTap(
                    onTap: onRetry,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh_rounded, color: Theme.of(context).primaryColor, size: 14),
                          const SizedBox(width: 4),
                          Text('Retry', style: TextStyle(color: Theme.of(context).primaryColor, fontWeight: FontWeight.bold, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  AppAnimations.scaleOnTap(
                    onTap: onRemove,
                    child: Icon(Icons.delete_outline_rounded, color: ext.textMuted, size: 24),
                  ),
                ])
              else
                Row(children: [
                  AppAnimations.scaleOnTap(
                    onTap: onPause,
                    child: Icon(
                        item.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        color: ext.warning, size: 24),
                  ),
                  if (!item.isCancelled) ...[
                    const SizedBox(width: 12),
                    AppAnimations.scaleOnTap(
                      onTap: onCancel,
                      child: Icon(Icons.close_rounded, color: ext.danger, size: 24),
                    ),
                  ],
                  if (item.isCancelled) ...[
                    const SizedBox(width: 12),
                    AppAnimations.scaleOnTap(
                      onTap: onRemove,
                      child: Icon(Icons.delete_outline_rounded, color: ext.textMuted, size: 24),
                    ),
                  ],
                ]),
            ],
          ),
          if (!isCompleted)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: _TelemetryProgressBar(
                itemId: item.id,
                isPaused: item.isPaused,
                color: statusColor,
                ext: ext,
              ),
            ),
        ],
      ),
    );
  }
}

class _TelemetryProgressBar extends StatelessWidget {
  final String itemId;
  final bool isPaused;
  final Color color;
  final AppThemeExtension ext;

  const _TelemetryProgressBar({
    required this.itemId,
    required this.isPaused,
    required this.color,
    required this.ext,
  });

  @override
  Widget build(BuildContext context) {
    final notifier = FileTransferService().telemetry[itemId];
    if (notifier == null) {
      return _bar(0.0, isPaused, 0.0, '--');
    }
    return ValueListenableBuilder<TransferTelemetry>(
      valueListenable: notifier,
      builder: (_, t, __) => _bar(
        t.progress,
        t.state == TelemetryState.paused || isPaused,
        t.speedMBs,
        t.eta,
      ),
    );
  }

  Widget _bar(double progress, bool paused, double mbPerSec, String eta) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              paused ? 'Paused' : '${(progress * 100).toInt()}%',
              style: TextStyle(
                  color: color, fontWeight: FontWeight.w800, fontSize: 12),
            ),
            if (!paused)
              Text(
                '${mbPerSec.toStringAsFixed(1)} MB/s • ETA $eta',
                style: TextStyle(
                    color: ext.textMuted, fontSize: 11, fontWeight: FontWeight.w500),
              ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            backgroundColor: color.withValues(alpha: 0.15),
            valueColor: AlwaysStoppedAnimation<Color>(color),
            minHeight: 6,
          ),
        ),
      ],
    );
  }
}
