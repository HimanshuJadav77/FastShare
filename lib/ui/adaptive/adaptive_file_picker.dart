import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

abstract class AdaptiveFilePicker {
  static Future<List<String>?> pickFiles(BuildContext context) async {
    if (Platform.isAndroid) {
      return _pickFilesAndroid(context);
    } else {
      return _pickFilesDesktop();
    }
  }

  /// Picks a single folder path to safely transfer large batches (e.g. 5000+ files)
  /// without hitting Android's 1MB Binder IPC or cache OOM limits.
  static Future<List<String>?> pickFolder() async {
    final dirPath = await FilePicker.platform.getDirectoryPath();
    if (dirPath != null && dirPath.isNotEmpty) {
      return [dirPath];
    }
    return null;
  }

  static Future<List<String>?> _pickFilesAndroid(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (result != null && result.paths.whereType<String>().isNotEmpty) {
        return result.paths.whereType<String>().toList();
      }
      return null;
    } catch (_) {
      if (!context.mounted) return null;
      return showModalBottomSheet<List<String>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const _StorageBrowserSheet(),
      );
    }
  }

  static Future<List<String>?> _pickFilesDesktop() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result != null) {
      return result.paths.whereType<String>().toList();
    }
    return null;
  }
}

class _StorageBrowserSheet extends StatefulWidget {
  const _StorageBrowserSheet();

  @override
  State<_StorageBrowserSheet> createState() => _StorageBrowserSheetState();
}

class _StorageBrowserSheetState extends State<_StorageBrowserSheet> {
  List<_FileItem> _items = [];
  String _currentPath = '/storage/emulated/0';
  final List<String> _selectedPaths = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadDirectory(_currentPath);
  }

  Future<void> _loadDirectory(String path) async {
    setState(() => _loading = true);
    try {
      final dir = Directory(path);
      if (await dir.exists()) {
        final entities = await dir.list().toList();
        final items = <_FileItem>[];
        for (final e in entities) {
          final stat = await e.stat();
          items.add(_FileItem(
            name: e.path.split('/').last,
            path: e.path,
            isDirectory: stat.type == FileSystemEntityType.directory,
            size: stat.type == FileSystemEntityType.file ? stat.size : null,
          ));
        }
        items.sort((a, b) {
          if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
        setState(() {
          _items = items;
          _currentPath = path;
          _loading = false;
        });
      }
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  void _toggleSelection(_FileItem item) {
    setState(() {
      if (_selectedPaths.contains(item.path)) {
        _selectedPaths.remove(item.path);
      } else {
        _selectedPaths.add(item.path);
      }
    });
  }

  void _navigateTo(_FileItem item) {
    if (item.isDirectory) {
      _loadDirectory(item.path);
    } else {
      _toggleSelection(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, controller) => Container(
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.dividerColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Text('Select Files', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                  const Spacer(),
                  if (_selectedPaths.isNotEmpty)
                    TextButton(
                      onPressed: () => Navigator.pop(context, _selectedPaths),
                      child: Text('Done (${_selectedPaths.length})', style: TextStyle(fontWeight: FontWeight.bold, color: theme.primaryColor)),
                    ),
                ],
              ),
            ),
            if (_currentPath != '/storage/emulated/0')
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Icon(Icons.folder, size: 16, color: theme.textTheme.bodySmall?.color),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_currentPath, style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis)),
                    TextButton(
                      onPressed: () => _loadDirectory('/storage/emulated/0'),
                      child: const Text('Root'),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      controller: controller,
                      itemCount: _items.length,
                      itemBuilder: (_, i) {
                        final item = _items[i];
                        final selected = _selectedPaths.contains(item.path);
                        return ListTile(
                          leading: Icon(
                            item.isDirectory
                                ? (selected ? Icons.folder_rounded : Icons.folder_outlined)
                                : (selected ? Icons.insert_drive_file_rounded : Icons.insert_drive_file_outlined),
                            color: selected ? theme.primaryColor : theme.iconTheme.color,
                          ),
                          title: Text(item.name, style: TextStyle(fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
                          subtitle: item.size != null
                              ? Text(_formatBytes(item.size!))
                              : null,
                          trailing: selected
                              ? Icon(Icons.check_circle_rounded, color: theme.primaryColor)
                              : item.isDirectory
                                  ? Icon(Icons.chevron_right_rounded, color: theme.iconTheme.color)
                                  : Icon(Icons.radio_button_unchecked_rounded, color: theme.iconTheme.color?.withValues(alpha: 0.38), size: 20),
                          onTap: () => _navigateTo(item),
                          selected: selected,
                          selectedTileColor: theme.primaryColor.withValues(alpha: 0.08),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

class _FileItem {
  final String name;
  final String path;
  final bool isDirectory;
  final int? size;

  _FileItem({required this.name, required this.path, required this.isDirectory, this.size});
}
