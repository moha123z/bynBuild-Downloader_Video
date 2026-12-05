import 'dart:io';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import '../models/video_models.dart';
import '../services/downloader_service.dart';

class DownloadsScreen extends StatefulWidget {
  final DownloaderService service;

  const DownloadsScreen({super.key, required this.service});

  @override
  State<DownloadsScreen> createState() => DownloadsScreenState();
}

class DownloadsScreenState extends State<DownloadsScreen> {
  List<DownloadedItem> _items = [];
  bool _loading = true;
  int _filterIndex = 0;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() => _loading = true);
    final list = await widget.service.getHistory();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _openItem(DownloadedItem item) async {
    final file = File(item.filePath);
    if (!await file.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الملف لم يعد موجودًا على الجهاز')),
      );
      return;
    }
    await OpenFilex.open(item.filePath);
  }

  Future<void> _shareItem(DownloadedItem item) async {
    final file = File(item.filePath);
    if (!await file.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الملف لم يعد موجودًا على الجهاز')),
      );
      return;
    }
    await Share.shareXFiles([XFile(item.filePath)], text: item.title);
  }

  Future<void> _deleteItem(DownloadedItem item) async {
    await widget.service.removeHistoryItem(item.id, deleteFile: true);
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filtered = _items.where((item) {
      if (_filterIndex == 1) return !item.isAudioOnly;
      if (_filterIndex == 2) return item.isAudioOnly;
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('الكل')),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.videocam_rounded, size: 18),
                label: Text('فيديو'),
              ),
              ButtonSegment(
                value: 2,
                icon: Icon(Icons.audiotrack_rounded, size: 18),
                label: Text('صوت'),
              ),
            ],
            selected: {_filterIndex},
            onSelectionChanged: (sel) => setState(() => _filterIndex = sel.first),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_open_rounded,
                            size: 64,
                            color: cs.onSurfaceVariant.withOpacity(0.5),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'لا توجد تحميلات في هذا القسم بعد',
                            style: TextStyle(
                              fontSize: 15,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        return Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: BorderSide(
                              color: cs.outlineVariant.withOpacity(0.45),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: item.isAudioOnly
                                            ? cs.tertiaryContainer
                                            : cs.primaryContainer,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        item.isAudioOnly
                                            ? Icons.music_note_rounded
                                            : Icons.movie_rounded,
                                        color: item.isAudioOnly
                                            ? cs.onTertiaryContainer
                                            : cs.onPrimaryContainer,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${item.qualityLabel} • ${DownloaderService.formatBytes(item.sizeBytes)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _openItem(item),
                                      icon: const Icon(Icons.play_arrow_rounded,
                                          size: 18),
                                      label: const Text('تشغيل'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _shareItem(item),
                                      icon: const Icon(Icons.share_rounded,
                                          size: 18),
                                      label: const Text('مشاركة'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _deleteItem(item),
                                      icon: Icon(Icons.delete_outline_rounded,
                                          size: 18, color: cs.error),
                                      label: Text('حذف',
                                          style: TextStyle(color: cs.error)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
