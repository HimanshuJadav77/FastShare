import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/theme/app_animations.dart';
import 'package:fastshare/ui/widgets/fs_app_bar.dart';
import 'package:fastshare/ui/widgets/shared/fast_share_logo.dart';
import 'package:fastshare/ui/widgets/shared/section_header.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String _getSpeedLabel(String speed) {
    switch (speed) {
      case 'low':
        return 'Power Saver (10-15 MB/s)';
      case 'standard':
        return 'Standard Speed (20-30 MB/s)';
      case 'high':
      default:
        return 'High Speed (40-50 MB/s)';
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final settings = ref.watch(settingsProvider);
    final ext = context.appColors;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: ListView(
                  physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(20, 76, 20, 40),
                  children: [
                    const SectionHeader(title: 'Device'),
                    _settingItem(
                      context,
                      ext,
                      title: 'Device Name',
                      value: settings.deviceName,
                      icon: Icons.badge_outlined,
                      onTap: () => _showNameDialog(context, ref, settings.deviceName),
                    ),

                    const SizedBox(height: 20),
                    const SectionHeader(title: 'Storage'),
                    _settingItem(
                      context,
                      ext,
                      title: 'Save Path',
                      value: settings.downloadPath,
                      icon: Icons.folder_outlined,
                      onTap: () async {
                        final result = await FilePicker.platform.getDirectoryPath();
                        if (result != null) {
                          ref.read(settingsProvider.notifier).setDownloadPath(result);
                        }
                      },
                    ),

                    const SizedBox(height: 20),
                    const SectionHeader(title: 'Transfer Performance'),
                    _settingItem(
                      context,
                      ext,
                      title: 'Transfer Speed',
                      value: _getSpeedLabel(settings.transferSpeed),
                      icon: Icons.bolt_rounded,
                      iconColor: ext.primaryOrange,
                      onTap: () => _showSpeedDialog(context, ref, ext, settings.transferSpeed),
                    ),

                    const SizedBox(height: 20),
                    const SectionHeader(title: 'Data'),
                    _settingItem(
                      context,
                      ext,
                      title: 'Clear History',
                      value: 'Clear Logs',
                      icon: Icons.delete_sweep_outlined,
                      iconColor: ext.danger,
                      onTap: () => _confirmClearHistory(context, ref, ext),
                    ),
                    const SizedBox(height: 10),
                    _settingItem(
                      context,
                      ext,
                      title: 'Diagnostics',
                      value: 'Debug Logs',
                      icon: Icons.terminal_outlined,
                      iconColor: ext.primaryOrange,
                      onTap: () => _showDiagnosticsDialog(context, ext),
                    ),

                    const SizedBox(height: 36),
                    const Center(
                      child: FastShareLogo(size: 52, showGlow: true),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        'FastShare v1.2.0',
                        style: TextStyle(fontSize: 12, color: ext.textMuted, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const FsAppBar(
            title: 'Settings',
            titleFontSize: 20,
          ),
        ],
      ),
    );
  }

  Widget _settingItem(
    BuildContext context,
    AppThemeExtension ext, {
    required String title,
    required String value,
    required IconData icon,
    Color? iconColor,
    required VoidCallback onTap,
  }) {
    return AppAnimations.scaleOnTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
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
                color: (iconColor ?? ext.primaryOrange).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor ?? ext.primaryOrange, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: ext.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: ext.textMuted, size: 18),
          ],
        ),
      ),
    );
  }

  void _showNameDialog(BuildContext context, WidgetRef ref, String currentName) {
    final controller = TextEditingController(text: currentName);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Device Name', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Device Name',
            hintStyle: const TextStyle(color: Color(0xFF6E6E73)),
            filled: true,
            fillColor: Colors.black,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF8E8E93))),
          ),
          TextButton(
            onPressed: () {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                ref.read(settingsProvider.notifier).setDeviceName(newName);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save', style: TextStyle(color: Color(0xFFFF6B00), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showSpeedDialog(BuildContext context, WidgetRef ref, AppThemeExtension ext, String currentSpeed) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Transfer Speed', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _speedOptionTile(
              context: ctx,
              ref: ref,
              ext: ext,
              title: 'High Speed (40-50 MB/s)',
              subtitle: 'Fastest (Multi-Stream)',
              value: 'high',
              isSelected: currentSpeed == 'high',
            ),
            const SizedBox(height: 8),
            _speedOptionTile(
              context: ctx,
              ref: ref,
              ext: ext,
              title: 'Standard Speed (20-30 MB/s)',
              subtitle: 'Balanced',
              value: 'standard',
              isSelected: currentSpeed == 'standard',
            ),
            const SizedBox(height: 8),
            _speedOptionTile(
              context: ctx,
              ref: ref,
              ext: ext,
              title: 'Power Saver (10-15 MB/s)',
              subtitle: 'Low Power',
              value: 'low',
              isSelected: currentSpeed == 'low',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Close', style: TextStyle(color: ext.textMuted, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _speedOptionTile({
    required BuildContext context,
    required WidgetRef ref,
    required AppThemeExtension ext,
    required String title,
    required String subtitle,
    required String value,
    required bool isSelected,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isSelected ? ext.primaryOrange.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected ? ext.primaryOrange.withValues(alpha: 0.5) : const Color(0x1FFFFFFF),
          width: 0.8,
        ),
      ),
      child: ListTile(
        title: Text(
          title,
          style: TextStyle(
            color: isSelected ? ext.primaryOrange : Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: ext.textMuted, fontSize: 11),
        ),
        trailing: isSelected
            ? Icon(Icons.check_circle_rounded, color: ext.primaryOrange, size: 20)
            : null,
        onTap: () {
          ref.read(settingsProvider.notifier).setTransferSpeed(value);
          Navigator.pop(context);
        },
      ),
    );
  }

  void _confirmClearHistory(BuildContext context, WidgetRef ref, AppThemeExtension ext) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Clear History?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        content: Text('Clear Transfer Records? Saved Files Remain.',
            style: TextStyle(color: ext.textMuted, fontSize: 13)),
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
            child: Text('Clear', style: TextStyle(color: ext.danger, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showDiagnosticsDialog(BuildContext context, AppThemeExtension ext) {
    final logs = FastLogger.exportLogs();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.terminal_rounded, color: Colors.orange, size: 20),
            SizedBox(width: 8),
            Text(
              'Diagnostics',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ],
        ),
        content: SizedBox(
          width: 600,
          height: 380,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                logs.isEmpty ? 'No Logs Available.' : logs,
                style: const TextStyle(
                  color: Color(0xFFCCCCCC),
                  fontFamily: 'monospace',
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              FastLogger.clearLogs();
              Navigator.pop(ctx);
            },
            child: Text('Clear', style: TextStyle(color: ext.textMuted)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: ext.primaryOrange,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: logs));
              if (ctx.mounted) {
                Navigator.pop(ctx);
                context.showAppSnackBar('Logs Copied');
              }
            },
          ),
        ],
      ),
    );
  }
}
