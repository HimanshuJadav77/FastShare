import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:wifi_ftp/core/providers.dart';
import 'package:wifi_ftp/ui/theme/app_theme.dart';
import 'package:wifi_ftp/ui/theme/app_animations.dart';
import 'package:wifi_ftp/ui/widgets/fs_app_bar.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final ext = context.appColors;

    return Scaffold(
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: ListView(
              padding: EdgeInsets.fromLTRB(20, FsAppBar.bodyTopPadding(context), 20, 40),
              children: [
                _sectionHeader('DEVICE'),
                _settingItem(context, ext,
                  title: 'Display Name',
                  value: settings.deviceName,
                  icon: Icons.badge_rounded,
                  onTap: () => _showNameDialog(context, ref, settings.deviceName),
                ),
                const SizedBox(height: 24),

                _sectionHeader('APPEARANCE'),
                _buildThemeSelector(context, ref, ext),
                const SizedBox(height: 24),

                _sectionHeader('STORAGE'),
                _settingItem(context, ext,
                  title: 'Save Location',
                  value: _truncatePath(settings.downloadPath),
                  icon: Icons.folder_open_rounded,
                  onTap: () async {
                    final result = await FilePicker.platform.getDirectoryPath();
                    if (result != null) {
                      ref.read(settingsProvider.notifier).setDownloadPath(result);
                    }
                  },
                ),
                const SizedBox(height: 24),

                _sectionHeader('DATA'),
                _settingItem(context, ext,
                  title: 'Clear Transfer History',
                  value: 'Remove all history records',
                  icon: Icons.delete_sweep_rounded,
                  iconColor: ext.danger,
                  onTap: () => _confirmClearHistory(context, ref, ext),
                ),
                const SizedBox(height: 24),

                _sectionHeader('ABOUT'),
                _settingItem(context, ext, title: 'Version', value: '1.2.0', icon: Icons.info_outline_rounded),
                const SizedBox(height: 8),
                _settingItem(context, ext, title: 'Developer', value: 'FastShare Team', icon: Icons.code_rounded),
              ],
            ),
          ),
          FsAppBar(title: 'Settings', onBack: () => Navigator.pop(context)),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) => Padding(
    padding: const EdgeInsets.only(left: 12, bottom: 12),
    child: Text(
      title,
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.grey, letterSpacing: 1.2),
    ),
  );

  String _truncatePath(String path) {
    if (path.length < 32) return path;
    return '...${path.substring(path.length - 29)}';
  }

  Widget _buildThemeSelector(BuildContext context, WidgetRef ref, AppThemeExtension ext) {
    final mode = ref.watch(themeProvider);
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: ext.antiGravityShadow,
      ),
      child: Column(children: [
        _themeItem(context, 'System Default', Icons.brightness_auto_rounded, ThemeMode.system, mode, ref, ext),
        Divider(height: 1, indent: 56, endIndent: 16, color: Theme.of(context).dividerColor.withValues(alpha: 0.5)),
        _themeItem(context, 'Light Mode', Icons.light_mode_rounded, ThemeMode.light, mode, ref, ext),
        Divider(height: 1, indent: 56, endIndent: 16, color: Theme.of(context).dividerColor.withValues(alpha: 0.5)),
        _themeItem(context, 'Dark Mode', Icons.dark_mode_rounded, ThemeMode.dark, mode, ref, ext),
      ]),
    );
  }

  Widget _themeItem(BuildContext context, String title, IconData icon, ThemeMode value, ThemeMode current, WidgetRef ref, AppThemeExtension ext) {
    final isSelected = value == current;
    return AppAnimations.scaleOnTap(
      onTap: () => ref.read(themeProvider.notifier).setTheme(value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        color: Colors.transparent,
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (isSelected ? Theme.of(context).primaryColor : Colors.grey).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: isSelected ? Theme.of(context).primaryColor : Colors.grey, size: 18),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Theme.of(context).colorScheme.onSurface))),
          if (isSelected) Icon(Icons.check_circle_rounded, color: Theme.of(context).primaryColor, size: 20),
        ]),
      ),
    );
  }

  Widget _settingItem(BuildContext context, AppThemeExtension ext, {
    required String title,
    required String value,
    required IconData icon,
    VoidCallback? onTap,
    Color? iconColor,
  }) {
    final color = iconColor ?? Theme.of(context).primaryColor;
    return AppAnimations.scaleOnTap(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(20),
          boxShadow: ext.antiGravityShadow,
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 16),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Theme.of(context).colorScheme.onSurface)),
              Text(value, style: TextStyle(color: ext.textMuted, fontSize: 11, fontWeight: FontWeight.bold)),
            ],
          )),
          if (onTap != null) Icon(Icons.chevron_right_rounded, color: ext.textMuted.withValues(alpha: 0.4), size: 18),
        ]),
      ),
    );
  }

  void _showNameDialog(BuildContext context, WidgetRef ref, String current) {
    final controller = TextEditingController(text: current);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Device Name',
          style: TextStyle(fontWeight: FontWeight.w900,
            color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
            letterSpacing: -0.5)),
        content: TextField(
          controller: controller,
          style: TextStyle(color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            labelText: 'Custom Name',
            labelStyle: TextStyle(color: context.appColors.textMuted),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Theme.of(context).primaryColor, width: 2),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w600))),
          TextButton(
            onPressed: () {
              ref.read(settingsProvider.notifier).setDeviceName(controller.text.trim());
              Navigator.pop(ctx);
            },
            child: const Text('Save', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _confirmClearHistory(BuildContext context, WidgetRef ref, AppThemeExtension ext) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Clear History?',
          style: TextStyle(fontWeight: FontWeight.w900,
            color: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black)),
        content: const Text('This will permanently remove all transfer history records.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w600))),
          TextButton(
            onPressed: () {
              ref.read(transferHistoryProvider.notifier).clear();
              Navigator.pop(ctx);
            },
            child: Text('Clear', style: TextStyle(color: ext.danger, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}