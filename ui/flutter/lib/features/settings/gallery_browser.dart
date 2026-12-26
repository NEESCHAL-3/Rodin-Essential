import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/surface_lines.dart';

class _RodinGalleryItem {
  const _RodinGalleryItem({required this.path, required this.modified});

  final String path;
  final DateTime modified;
}

class RodinGalleryBrowser extends StatefulWidget {
  const RodinGalleryBrowser({required this.permissionState});

  final int permissionState;

  @override
  State<RodinGalleryBrowser> createState() => _RodinGalleryBrowserState();
}

class _RodinGalleryBrowserState extends State<RodinGalleryBrowser> {
  static const int _maxItems = 360;

  static const List<String> _roots = <String>[
    '/storage/emulated/0/DCIM',
    '/storage/emulated/0/Pictures',
    '/storage/emulated/0/Download',
  ];

  bool _loading = true;
  String? _error;
  List<_RodinGalleryItem> _items = const <_RodinGalleryItem>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _supported(String path) {
    final String lower = path.toLowerCase();

    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp');
  }

  Future<bool> _readable(File file) async {
    try {
      final RandomAccessFile handle = await file.open(mode: FileMode.read);
      await handle.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _load() async {
    final List<_RodinGalleryItem> result = <_RodinGalleryItem>[];
    final Set<String> seen = <String>{};

    try {
      for (final String rootPath in _roots) {
        if (result.length >= _maxItems) {
          break;
        }

        final Directory root = Directory(rootPath);

        if (!await root.exists()) {
          continue;
        }

        try {
          await for (final FileSystemEntity entity in root.list(
            recursive: true,
            followLinks: false,
          )) {
            if (result.length >= _maxItems) {
              break;
            }

            if (entity is! File) {
              continue;
            }

            final String path = entity.path;

            if (!_supported(path) || !seen.add(path)) {
              continue;
            }

            if (!await _readable(entity)) {
              continue;
            }

            DateTime modified;

            try {
              modified = await entity.lastModified();
            } catch (_) {
              modified = DateTime.fromMillisecondsSinceEpoch(0);
            }

            result.add(_RodinGalleryItem(path: path, modified: modified));
          }
        } catch (_) {}
      }

      result.sort(
        (_RodinGalleryItem a, _RodinGalleryItem b) =>
            b.modified.compareTo(a.modified),
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _items = result;
        _loading = false;

        if (result.isEmpty) {
          _error = widget.permissionState == 1
              ? 'Android granted selected-photo '
                    'access, but no readable JPG, '
                    'PNG or WebP files were exposed '
                    'through the shared media paths.'
              : 'No readable JPG, PNG or WebP '
                    'images were found in DCIM, '
                    'Pictures or Download.';
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _loading = false;
        _error = 'Unable to read the shared media library.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return SafeArea(
      child: Material(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: <Widget>[
            const SizedBox(height: 9),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: colors.outline.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Choose background',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.25,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.permissionState == 1
                              ? 'Selected-photo access'
                              : 'Photos on this device',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: RodinSurfaceLines.divider(colors)),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(3),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 3,
                            mainAxisSpacing: 3,
                          ),
                      itemCount: _items.length,
                      itemBuilder: (BuildContext context, int index) {
                        final _RodinGalleryItem item = _items[index];

                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            Navigator.of(context).pop(item.path);
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Image.file(
                              File(item.path),
                              fit: BoxFit.cover,
                              cacheWidth: 360,
                              filterQuality: FilterQuality.low,
                              gaplessPlayback: true,
                              errorBuilder:
                                  (
                                    BuildContext context,
                                    Object error,
                                    StackTrace? stack,
                                  ) {
                                    return ColoredBox(
                                      color: colors.surfaceContainer,
                                      child: Icon(
                                        Icons.broken_image_outlined,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    );
                                  },
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
