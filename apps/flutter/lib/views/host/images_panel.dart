import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';

/// Guest OS images on the node: what is installed and what can be pulled.
class ImagesPanel extends StatefulWidget {
  final bool canImport;

  const ImagesPanel({super.key, required this.canImport});

  @override
  State<ImagesPanel> createState() => _ImagesPanelState();
}

class _ImagesPanelState extends State<ImagesPanel> {
  Images? _images;
  String? _error;
  Timer? _timer;
  bool _busy = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final images = await AppScope.read(context).api.images();
      if (!mounted) return;
      setState(() {
        _images = images;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _pull(String name) async {
    setState(() => _busy = true);
    try {
      await AppScope.read(context).api.pullImage(name);
      await _refresh();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A node on this machine reads the same disk the picker does. A remote node
  /// does not: `/v1/images/import` takes a path on the *node*, so it is typed.
  bool get _localNode {
    final host = AppScope.read(context).settings?.origin.host;
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  Future<void> _import() async {
    final path = _localNode ? await _pickFile() : await _askNodePath();
    if (path == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await AppScope.read(context).api.importImage(path);
      await _refresh();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _pickFile() async {
    const typeGroup = XTypeGroup(label: 'Installer ISO or qcow2 disk', extensions: ['iso', 'qcow2', 'img']);
    final file = await openFile(acceptedTypeGroups: const [typeGroup]);
    return file?.path;
  }

  Future<String?> _askNodePath() async {
    final controller = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (context) {
        void submit() => Navigator.pop(context, controller.text.trim());
        return AlertDialog(
          backgroundColor: Palette.panel,
          title: const Text('Import from the node'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This node runs on another machine, so the file has to be on that '
                'machine already. Give the path as the node sees it.',
                style: TextStyle(fontSize: 11.5, color: Palette.muted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                autofocus: true,
                style: const TextStyle(fontFamily: 'Menlo', fontSize: 12),
                decoration: const InputDecoration(hintText: '/srv/images/windows.iso'),
                onSubmitted: (_) => submit(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            TextButton(onPressed: submit, child: const Text('Import')),
          ],
        );
      },
    );
    controller.dispose();
    return path == null || path.isEmpty ? null : path;
  }

  @override
  Widget build(BuildContext context) {
    final images = _images;
    if (images == null) {
      return Panel(
        title: 'Guest images',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            EmptyHint(_error ?? 'Loading images…'),
            ErrorNote(_error),
          ],
        ),
      );
    }
    final names = <String>{
      ...images.catalog.map((c) => c.name),
      ...images.installed.map((i) => i.name),
      ...images.downloads.keys,
    }.toList();
    final failures = images.downloads.entries.where((e) => e.value.error != null).toList();
    return Panel(
      title: 'Guest images',
      trailing: widget.canImport
          ? AppButton(
              _localNode ? 'Add ISO or disk…' : 'Import node path…',
              compact: true,
              onPressed: _busy ? null : _import,
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final name in names) _row(images, name),
          if (failures.isNotEmpty)
            for (final failure in failures)
              ErrorNote('${failure.key}: ${failure.value.error!}'),
          ErrorNote(_error),
          const SizedBox(height: 6),
          Text(
            'ISOs (a Windows installer too) and qcow2 disks in ${images.dir} can be deployed from the console.',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: Palette.faint),
          ),
        ],
      ),
    );
  }

  Widget _row(Images images, String name) {
    LocalImage? local;
    for (final image in images.installed) {
      if (image.name == name) {
        local = image;
        break;
      }
    }
    CatalogImage? catalog;
    for (final image in images.catalog) {
      if (image.name == name) {
        catalog = image;
        break;
      }
    }
    final title = catalog?.title ?? (local == null ? 'Custom image' : _localTitle(local));
    final download = images.downloads[name];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.border))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5)),
                Text(title, style: const TextStyle(fontSize: 10.5, color: Palette.muted)),
              ],
            ),
          ),
          if (local != null)
            Text('installed · ${bytes(local.sizeBytes)}', style: const TextStyle(fontSize: 10.5, color: Palette.good))
          else if (download != null && download.error == null)
            Text(
              download.import
                  ? 'copying…'
                  : download.fraction == null
                      ? 'downloading…'
                      : 'downloading ${(download.fraction! * 100).floor()}%',
              style: const TextStyle(fontSize: 10.5, fontFamily: 'Menlo', color: Palette.accent),
            )
          else
            AppButton(
              download?.error != null ? 'Retry' : 'Download',
              compact: true,
              onPressed: _busy ? null : () => _pull(name),
            ),
        ],
      ),
    );
  }

  String _localTitle(LocalImage image) {
    if (image.kind == 'disk') return 'Custom disk';
    final what = image.iso?.windows == true ? 'Windows installer' : 'Installer ISO';
    final arch = switch (image.iso?.arch) {
      'aarch64' => ' · ARM64',
      'x86_64' => ' · x64',
      _ => '',
    };
    return '$what$arch';
  }
}
