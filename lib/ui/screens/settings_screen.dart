import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/theme/app_animations.dart';
import 'package:fastshare/ui/widgets/fs_app_bar.dart';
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
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 76, 20, 40),
                  children: [
                    const SectionHeader(title: 'Device'),
                    _settingItem(
                      context,
                      ext,
                      title: 'Device Name',
                      value: settings.deviceName,
                      icon: Icons.badge_outlined,
                      onTap: () =>
                          _showNameDialog(context, ref, settings.deviceName),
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
                        final result = await FilePicker.platform
                            .getDirectoryPath();
                        if (result != null) {
                          ref
                              .read(settingsProvider.notifier)
                              .setDownloadPath(result);
                        }
                      },
                    ),

                    const SizedBox(height: 36),
                    const Center(
                      child: Icon(
                        Icons.tune_rounded,
                        color: AppTheme.primaryOrange,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        'FastShare v1.2.0',
                        style: TextStyle(
                          fontSize: 12,
                          color: ext.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const FsAppBar(title: 'Settings', titleFontSize: 20),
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
              child: Icon(
                icon,
                color: iconColor ?? ext.primaryOrange,
                size: 20,
              ),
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

  void _showNameDialog(
    BuildContext context,
    WidgetRef ref,
    String currentName,
  ) {
    final controller = TextEditingController(text: currentName);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Device Name',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Device Name',
            hintStyle: const TextStyle(color: Color(0xFF6E6E73)),
            filled: true,
            fillColor: Colors.black,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF8E8E93)),
            ),
          ),
          TextButton(
            onPressed: () {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                ref.read(settingsProvider.notifier).setDeviceName(newName);
              }
              Navigator.pop(ctx);
            },
            child: const Text(
              'Save',
              style: TextStyle(
                color: Color(0xFFFF6B00),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
