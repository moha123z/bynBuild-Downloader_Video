import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import '../models/video_models.dart';
import '../services/downloader_service.dart';

class HomeScreen extends StatefulWidget {
  final DownloaderService service;
  final VoidCallback onDownloadCompleted;

  const HomeScreen({
    super.key,
    required this.service,
    required this.onDownloadCompleted,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _urlController = TextEditingController();
  StreamSubscription<DownloadProgressEvent>? _progressSub;

  bool _isFetching = false;
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  String _downloadStatus = '';
  String? _errorMessage;

  VideoMetadata? _metadata;
  bool _selectedAudioOnly = false;
  MediaOption? _selectedOption;

  @override
  void initState() {
    super.initState();
    _progressSub = widget.service.progressStream.listen((event) {
      if (!mounted) return;
      setState(() {
        _downloadProgress = event.progress;
        _downloadStatus = event.status;
      });
    });
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _showSnack('الحافظة فارغة حاليًا');
      return;
    }
    setState(() {
      _urlController.text = text;
      _errorMessage = null;
    });
  }

  bool _isValidHttpUrl(String input) {
    final uri = Uri.tryParse(input.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> _analyzeUrl() async {
    FocusScope.of(context).unfocus();
    final url = _urlController.text.trim();
    if (!_isValidHttpUrl(url)) {
      setState(() {
        _errorMessage = 'من فضلك أدخل رابطًا صحيحًا يبدأ بـ http:// أو https://';
      });
      return;
    }

    setState(() {
      _isFetching = true;
      _errorMessage = null;
      _metadata = null;
      _selectedOption = null;
    });

    try {
      final info = await widget.service.fetchVideoInfo(url);
      if (!mounted) return;
      final filtered = info.options
          .where((o) => o.isAudioOnly == _selectedAudioOnly)
          .toList();
      setState(() {
        _metadata = info;
        _selectedOption = filtered.isNotEmpty
            ? filtered.first
            : (info.options.isNotEmpty ? info.options.first : null);
        _isFetching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isFetching = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _switchMediaType(bool audioOnly) {
    if (_metadata == null) return;
    final filtered =
        _metadata!.options.where((o) => o.isAudioOnly == audioOnly).toList();
    setState(() {
      _selectedAudioOnly = audioOnly;
      _selectedOption = filtered.isNotEmpty ? filtered.first : null;
    });
  }

  Future<void> _startDownload() async {
    final meta = _metadata;
    final option = _selectedOption;
    final url = _urlController.text.trim();
    if (meta == null || option == null || url.isEmpty) return;

    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
      _downloadStatus = 'جاري تجهيز التحميل...';
      _errorMessage = null;
    });

    try {
      final savedItem = await widget.service.downloadMedia(
        url: url,
        metadata: meta,
        option: option,
      );
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _downloadProgress = 100.0;
      });
      widget.onDownloadCompleted();
      _showCompletedDialog(savedItem);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _cancelDownload() async {
    await widget.service.cancelDownload();
    if (!mounted) return;
    setState(() {
      _isDownloading = false;
      _downloadStatus = 'تم إلغاء التحميل';
    });
  }

  void _showCompletedDialog(DownloadedItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 28),
            SizedBox(width: 10),
            Expanded(child: Text('تم التحميل بنجاح')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'المساحة الفعلية: ${DownloaderService.formatBytes(item.sizeBytes)}',
              style: TextStyle(color: Theme.of(ctx).colorScheme.primary),
            ),
            const SizedBox(height: 4),
            const Text(
              'تم الحفظ في مجلد: Download/VideoDownloader',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              OpenFilex.open(item.filePath);
            },
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('فتح الملف'),
          ),
        ],
      ),
    );
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filteredOptions = _metadata?.options
            .where((o) => o.isAudioOnly == _selectedAudioOnly)
            .toList() ??
        [];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  cs.primary.withOpacity(0.18),
                  cs.secondary.withOpacity(0.10),
                ],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: cs.primary.withOpacity(0.25)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.public_rounded, size: 22),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'حمّل من أي منصة في العالم بضغطة واحدة',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _PlatformChip(label: 'YouTube'),
                    _PlatformChip(label: 'TikTok'),
                    _PlatformChip(label: 'Instagram'),
                    _PlatformChip(label: 'Facebook'),
                    _PlatformChip(label: 'X / Twitter'),
                    _PlatformChip(label: 'Reddit'),
                    _PlatformChip(label: '+1000 موقع'),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'رابط الفيديو أو المقطع',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _urlController,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.url,
                    enabled: !_isFetching && !_isDownloading,
                    decoration: InputDecoration(
                      hintText: 'https://...',
                      hintTextDirection: TextDirection.ltr,
                      prefixIcon: const Icon(Icons.link_rounded),
                      suffixIcon: _urlController.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'مسح الرابط',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                setState(() {
                                  _urlController.clear();
                                  _metadata = null;
                                  _errorMessage = null;
                                });
                              },
                            )
                          : null,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: (_isFetching || _isDownloading)
                            ? null
                            : _pasteFromClipboard,
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: const Text('لصق الرابط'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: (_isFetching || _isDownloading)
                              ? null
                              : _analyzeUrl,
                          icon: _isFetching
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.search_rounded),
                          label: Text(
                            _isFetching
                                ? 'جاري الفحص...'
                                : 'فحص الرابط وإظهار المساحة',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          if (_isFetching) ...[
            const SizedBox(height: 20),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Padding(
                padding: EdgeInsets.all(22),
                child: Column(
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 14),
                    Text(
                      'جاري جلب بيانات الفيديو وحساب مساحة كل جودة...',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ],

          if (_errorMessage != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.errorContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, color: cs.onErrorContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        color: cs.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (_metadata != null && !_isFetching) ...[
            const SizedBox(height: 18),

            Card(
              elevation: 0,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: cs.outlineVariant.withOpacity(0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_metadata!.thumbnail.isNotEmpty)
                    Stack(
                      children: [
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Image.network(
                            _metadata!.thumbnail,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: cs.surfaceContainerHighest,
                              child: const Icon(Icons.movie_rounded, size: 48),
                            ),
                          ),
                        ),
                        if (_metadata!.durationSeconds > 0)
                          Positioned(
                            bottom: 10,
                            left: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.78),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                DownloaderService.formatDuration(
                                    _metadata!.durationSeconds),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _metadata!.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_metadata!.uploader.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(Icons.person_outline_rounded,
                                  size: 16, color: cs.onSurfaceVariant),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  _metadata!.uploader,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            SegmentedButton<bool>(
              segments: const [
                ButtonSegment<bool>(
                  value: false,
                  icon: Icon(Icons.videocam_rounded),
                  label: Text('فيديو بالصوت (MP4)'),
                ),
                ButtonSegment<bool>(
                  value: true,
                  icon: Icon(Icons.audiotrack_rounded),
                  label: Text('صوت فقط (MP3)'),
                ),
              ],
              selected: {_selectedAudioOnly},
              onSelectionChanged: _isDownloading
                  ? null
                  : (selection) => _switchMediaType(selection.first),
              style: ButtonStyle(
                padding: WidgetStateProperty.all(
                  const EdgeInsets.symmetric(vertical: 12),
                ),
                shape: WidgetStateProperty.all(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 14),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _selectedAudioOnly
                      ? 'اختر جودة الصوت:'
                      : 'اختر جودة الفيديو:',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                Text(
                  'المساحة قبل التحميل',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            ...filteredOptions.map((opt) {
              final isSelected = _selectedOption == opt;
              final sizeText = DownloaderService.formatBytes(opt.sizeBytes);

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _isDownloading
                      ? null
                      : () => setState(() => _selectedOption = opt),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? cs.primaryContainer.withOpacity(0.55)
                          : cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected
                            ? cs.primary
                            : cs.outlineVariant.withOpacity(0.45),
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: isSelected ? cs.primary : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'الصيغة: ${opt.extension.toUpperCase()}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: cs.primary.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.sd_storage_rounded,
                                  size: 15, color: cs.primary),
                              const SizedBox(width: 5),
                              Text(
                                sizeText,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  color: cs.primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),

            const SizedBox(height: 12),

            if (_isDownloading)
              Card(
                elevation: 0,
                color: cs.surfaceContainerHigh,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              _downloadStatus,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          Text(
                            '${_downloadProgress.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: _downloadProgress > 0
                              ? (_downloadProgress / 100.0).clamp(0.0, 1.0)
                              : null,
                          minHeight: 8,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _cancelDownload,
                        icon: const Icon(Icons.cancel_rounded),
                        label: const Text('إلغاء التحميل'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: cs.error,
                          side: BorderSide(color: cs.error),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              FilledButton.icon(
                onPressed: _selectedOption == null ? null : _startDownload,
                icon: const Icon(Icons.download_rounded, size: 22),
                label: Text(
                  _selectedOption == null
                      ? 'اختر جودة للتحميل'
                      : 'ابدأ التحميل الآن (${DownloaderService.formatBytes(_selectedOption!.sizeBytes)})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _PlatformChip extends StatelessWidget {
  final String label;
  const _PlatformChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: cs.surface.withOpacity(0.8),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}
