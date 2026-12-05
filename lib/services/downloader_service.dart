import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/video_models.dart';

class DownloadProgressEvent {
  final double progress;
  final String status;

  const DownloadProgressEvent({
    required this.progress,
    required this.status,
  });
}

class DownloaderService {
  static const MethodChannel _channel = MethodChannel('com.downloader/ytdlp');
  static const EventChannel _progressChannel = EventChannel('com.downloader/progress');
  static const String _historyKey = 'downloaded_media_history_v1';

  Stream<DownloadProgressEvent> get progressStream {
    return _progressChannel.receiveBroadcastStream().map((event) {
      if (event is Map) {
        final prog = (event['progress'] is num) ? (event['progress'] as num).toDouble() : 0.0;
        final status = (event['status'] ?? 'جاري التحميل...').toString();
        return DownloadProgressEvent(progress: prog, status: status);
      }
      return const DownloadProgressEvent(progress: 0.0, status: 'جاري التحميل...');
    });
  }

  Future<bool> hasInternetConnection() async {
    try {
      final result = await InternetAddress.lookup('example.com')
          .timeout(const Duration(seconds: 5));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> ensureStoragePermission() async {
    if (!Platform.isAndroid) return true;
    final status = await Permission.storage.status;
    if (status.isGranted || status.isLimited) return true;
    await Permission.storage.request();
    return true;
  }

  Future<VideoMetadata> fetchVideoInfo(String url) async {
    final online = await hasInternetConnection();
    if (!online) {
      throw Exception('لا يوجد اتصال بالإنترنت. تحقق من الشبكة وحاول مجددًا.');
    }

    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getVideoInfo',
        {'url': url},
      );
      if (result == null) {
        throw Exception('لم يتم استلام بيانات من الرابط.');
      }
      return VideoMetadata.fromMap(result);
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'تعذر تحليل الرابط');
    }
  }

  Future<DownloadedItem> downloadMedia({
    required String url,
    required VideoMetadata metadata,
    required MediaOption option,
  }) async {
    final online = await hasInternetConnection();
    if (!online) {
      throw Exception('لا يوجد اتصال بالإنترنت أثناء بدء التحميل.');
    }

    await ensureStoragePermission();

    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'downloadMedia',
        {
          'url': url,
          'title': metadata.title,
          'formatId': option.formatId,
          'isAudioOnly': option.isAudioOnly,
          'audioQuality': option.audioQuality,
          'extension': option.extension,
        },
      );

      if (result == null) {
        throw Exception('فشل حفظ الملف.');
      }

      final filePath = (result['filePath'] ?? '').toString();
      final fileName = (result['fileName'] ?? '').toString();
      final actualSize = (result['fileSize'] is num)
          ? (result['fileSize'] as num).toInt()
          : option.sizeBytes;

      final item = DownloadedItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        title: metadata.title,
        filePath: filePath,
        fileName: fileName,
        sizeBytes: actualSize,
        isAudioOnly: option.isAudioOnly,
        qualityLabel: option.label,
        createdAtIso: DateTime.now().toIso8601String(),
      );

      await saveHistoryItem(item);
      return item;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'حدث خطأ أثناء التحميل');
    }
  }

  Future<void> cancelDownload() async {
    try {
      await _channel.invokeMethod('cancelDownload');
    } catch (_) {}
  }

  Future<String> updateEngine() async {
    final online = await hasInternetConnection();
    if (!online) {
      throw Exception('لا يوجد اتصال بالإنترنت لتحديث المحرك.');
    }
    try {
      final res = await _channel.invokeMethod<String>('updateEngine');
      if (res == 'DONE') return 'تم تحديث محرك التحميل إلى أحدث إصدار بنجاح';
      if (res == 'ALREADY_UP_TO_DATE') return 'محرك التحميل محدّث بالفعل إلى آخر إصدار';
      return 'اكتمل فحص التحديثات ($res)';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'فشل تحديث المحرك');
    }
  }

  Future<List<DownloadedItem>> getHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_historyKey) ?? [];
    final items = <DownloadedItem>[];
    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        items.add(DownloadedItem.fromJson(decoded));
      } catch (_) {}
    }
    return items;
  }

  Future<void> saveHistoryItem(DownloadedItem item) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await getHistory();
    current.insert(0, item);
    final encoded = current.map((e) => jsonEncode(e.toJson())).toList();
    await prefs.setStringList(_historyKey, encoded);
  }

  Future<void> removeHistoryItem(String id, {bool deleteFile = true}) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await getHistory();
    final target = current.where((e) => e.id == id).firstOrNull;
    if (deleteFile && target != null && target.filePath.isNotEmpty) {
      try {
        final file = File(target.filePath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    current.removeWhere((e) => e.id == id);
    final encoded = current.map((e) => jsonEncode(e.toJson())).toList();
    await prefs.setStringList(_historyKey, encoded);
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return 'مساحة تلقائية';
    const units = ['B', 'KB', 'MB', 'GB'];
    double size = bytes.toDouble();
    int unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    final formatted = size >= 100 ? size.toStringAsFixed(0) : size.toStringAsFixed(1);
    return '$formatted ${units[unitIndex]}';
  }

  static String formatDuration(int seconds) {
    if (seconds <= 0) return '';
    final hrs = seconds ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    if (hrs > 0) {
      return '$hrs:$mm:$ss';
    }
    return '$mm:$ss';
  }
}
