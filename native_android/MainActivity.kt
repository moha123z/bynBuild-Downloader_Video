package com.downloader.video_downloader

import android.media.MediaScannerConnection
import android.os.Environment
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.yausername.youtubedl_android.mapper.VideoFormat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    private val methodChannelName = "com.downloader/ytdlp"
    private val progressChannelName = "com.downloader/progress"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    @Volatile
    private var isEngineInitialized = false

    @Volatile
    private var progressSink: EventChannel.EventSink? = null

    private val currentProcessId = "active_download_task"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, progressChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, rawResult ->
                val replied = AtomicBoolean(false)

                fun replySuccess(data: Any?) {
                    if (replied.compareAndSet(false, true)) {
                        runOnUiThread { rawResult.success(data) }
                    }
                }

                fun replyError(code: String, message: String) {
                    if (replied.compareAndSet(false, true)) {
                        runOnUiThread { rawResult.error(code, message, null) }
                    }
                }

                when (call.method) {
                    "getVideoInfo" -> {
                        val url = call.argument<String>("url")?.trim().orEmpty()
                        if (url.isEmpty()) {
                            replyError("INVALID_URL", "الرابط فارغ")
                            return@setMethodCallHandler
                        }
                        scope.launch {
                            try {
                                ensureInitialized()
                                val request = YoutubeDLRequest(url).apply {
                                    addOption("--no-playlist")
                                    addOption("--no-warnings")
                                }
                                val info = YoutubeDL.getInstance().getInfo(request)
                                val durationSec = (info.duration as? Number)?.toInt() ?: 0
                                val formats = info.formats ?: emptyList()

                                val optionsList = buildMediaOptions(
                                    formats = formats,
                                    durationSec = durationSec,
                                    fallbackSize = info.filesize.takeIf { it > 0 } ?: info.filesizeApprox
                                )

                                val response = mapOf(
                                    "title" to (info.title?.takeIf { it.isNotBlank() } ?: "فيديو بدون عنوان"),
                                    "uploader" to (info.uploader ?: ""),
                                    "thumbnail" to (info.thumbnail ?: ""),
                                    "duration" to durationSec,
                                    "options" to optionsList
                                )
                                replySuccess(response)
                            } catch (e: Exception) {
                                val msg = parseFriendlyError(e.message)
                                replyError("FETCH_ERROR", msg)
                            }
                        }
                    }

                    "downloadMedia" -> {
                        val url = call.argument<String>("url")?.trim().orEmpty()
                        val title = call.argument<String>("title")?.trim().orEmpty()
                        val formatId = call.argument<String>("formatId")?.trim().orEmpty()
                        val isAudioOnly = call.argument<Boolean>("isAudioOnly") ?: false
                        val audioQuality = call.argument<String>("audioQuality") ?: "0"
                        val extension = call.argument<String>("extension") ?: if (isAudioOnly) "mp3" else "mp4"

                        if (url.isEmpty()) {
                            replyError("INVALID_URL", "الرابط غير صالح")
                            return@setMethodCallHandler
                        }

                        scope.launch {
                            try {
                                ensureInitialized()
                                val downloadsDir = File(
                                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                                    "VideoDownloader"
                                )
                                if (!downloadsDir.exists()) {
                                    downloadsDir.mkdirs()
                                }

                                val safeBaseName = sanitizeFileName(title.ifEmpty { "media_${System.currentTimeMillis()}" })
                                val uniqueSuffix = (System.currentTimeMillis() % 10000).toString()
                                val finalBaseName = "${safeBaseName}_$uniqueSuffix"
                                val outputTemplate = File(downloadsDir, "$finalBaseName.%(ext)s").absolutePath

                                val request = YoutubeDLRequest(url).apply {
                                    addOption("--no-playlist")
                                    addOption("--no-mtime")
                                    addOption("-o", outputTemplate)

                                    if (isAudioOnly) {
                                        if (formatId.isNotEmpty() && formatId != "bestaudio") {
                                            addOption("-f", "$formatId/bestaudio/best")
                                        } else {
                                            addOption("-f", "bestaudio/best")
                                        }
                                        addOption("-x")
                                        addOption("--audio-format", extension)
                                        addOption("--audio-quality", audioQuality)
                                    } else {
                                        if (formatId.isNotEmpty() && formatId != "best") {
                                            addOption(
                                                "-f",
                                                "$formatId+bestaudio[ext=m4a]/$formatId+bestaudio/$formatId/bestvideo+bestaudio/best"
                                            )
                                        } else {
                                            addOption("-f", "bestvideo[ext=mp4]+bestaudio[ext=m4a]/bestvideo+bestaudio/best")
                                        }
                                        addOption("--merge-output-format", "mp4")
                                    }
                                }

                                sendProgress(0.0, "جاري بدء التحميل...")

                                YoutubeDL.getInstance().execute(request, currentProcessId) { progress, eta, _ ->
                                    val clamped = progress.coerceIn(0f, 100f).toDouble()
                                    val statusText = when {
                                        clamped >= 99.0 -> "جاري دمج ومعالجة الملف النهائي..."
                                        eta > 0 -> "جاري التحميل... (${eta} ثانية متبقية)"
                                        else -> "جاري التحميل..."
                                    }
                                    sendProgress(clamped, statusText)
                                }

                                val savedFile = downloadsDir.listFiles()
                                    ?.firstOrNull { it.name.startsWith(finalBaseName) }
                                    ?: throw IllegalStateException("تعذر العثور على الملف بعد التحميل")

                                MediaScannerConnection.scanFile(
                                    applicationContext,
                                    arrayOf(savedFile.absolutePath),
                                    null,
                                    null
                                )

                                sendProgress(100.0, "اكتمل التحميل بنجاح!")

                                replySuccess(
                                    mapOf(
                                        "filePath" to savedFile.absolutePath,
                                        "fileName" to savedFile.name,
                                        "fileSize" to savedFile.length()
                                    )
                                )
                            } catch (e: Exception) {
                                val msg = parseFriendlyError(e.message)
                                replyError("DOWNLOAD_ERROR", msg)
                            }
                        }
                    }

                    "cancelDownload" -> {
                        val destroyed = YoutubeDL.getInstance().destroyProcessById(currentProcessId)
                        replySuccess(destroyed)
                    }

                    "updateEngine" -> {
                        scope.launch {
                            try {
                                ensureInitialized()
                                val status = YoutubeDL.getInstance().updateYoutubeDL(applicationContext)
                                replySuccess(status?.name ?: "DONE")
                            } catch (e: Exception) {
                                replyError("UPDATE_ERROR", parseFriendlyError(e.message))
                            }
                        }
                    }

                    else -> runOnUiThread { rawResult.notImplemented() }
                }
            }
    }

    @Synchronized
    private fun ensureInitialized() {
        if (!isEngineInitialized) {
            YoutubeDL.getInstance().init(applicationContext)
            FFmpeg.getInstance().init(applicationContext)
            isEngineInitialized = true
        }
    }

    private fun sendProgress(progress: Double, status: String) {
        runOnUiThread {
            progressSink?.success(
                mapOf(
                    "progress" to progress,
                    "status" to status
                )
            )
        }
    }

    private fun estimateFormatBytes(format: VideoFormat, durationSec: Int): Long {
        if (format.filesize > 0L) return format.filesize
        if (format.filesizeApprox > 0L) return format.filesizeApprox
        val bitrateKbps = when {
            format.tbr > 0.0 -> format.tbr
            format.vbr > 0.0 || format.abr > 0.0 -> (format.vbr.coerceAtLeast(0.0) + format.abr.coerceAtLeast(0.0))
            else -> 0.0
        }
        if (bitrateKbps > 0.0 && durationSec > 0) {
            return ((bitrateKbps * 1000.0 / 8.0) * durationSec).toLong()
        }
        return 0L
    }

    private fun buildMediaOptions(
        formats: List<VideoFormat>,
        durationSec: Int,
        fallbackSize: Long
    ): List<Map<String, Any>> {
        val result = mutableListOf<Map<String, Any>>()

        val audioFormats = formats.filter {
            val vcodec = it.vcodec ?: "none"
            val acodec = it.acodec ?: "none"
            vcodec == "none" && acodec != "none"
        }

        val bestAudioBytes = audioFormats
            .map { estimateFormatBytes(it, durationSec) }
            .filter { it > 0L }
            .maxOrNull()
            ?: if (durationSec > 0) ((128.0 * 1000.0 / 8.0) * durationSec).toLong() else 0L

        val videoCandidates = formats.filter {
            val vcodec = it.vcodec ?: ""
            val ext = (it.ext ?: "").lowercase()
            (vcodec.isNotEmpty() && vcodec != "none") ||
                it.height > 0 ||
                ext in listOf("mp4", "webm", "mkv", "mov")
        }

        val groupedByHeight = linkedMapOf<Int, VideoFormat>()
        for (fmt in videoCandidates) {
            val h = fmt.height
            val existing = groupedByHeight[h]
            if (existing == null) {
                groupedByHeight[h] = fmt
            } else {
                val existingIsMp4 = (existing.ext ?: "").equals("mp4", ignoreCase = true)
                val currentIsMp4 = (fmt.ext ?: "").equals("mp4", ignoreCase = true)
                val existingHasAudio = (existing.acodec ?: "none") != "none"
                val currentHasAudio = (fmt.acodec ?: "none") != "none"

                val currentBetter = when {
                    currentIsMp4 && !existingIsMp4 -> true
                    !currentIsMp4 && existingIsMp4 -> false
                    currentHasAudio && !existingHasAudio -> true
                    else -> estimateFormatBytes(fmt, durationSec) > estimateFormatBytes(existing, durationSec)
                }
                if (currentBetter) {
                    groupedByHeight[h] = fmt
                }
            }
        }

        val sortedHeights = groupedByHeight.keys.sortedDescending()
        for (h in sortedHeights) {
            val fmt = groupedByHeight[h] ?: continue
            val fmtId = fmt.formatId ?: continue
            val hasAudio = (fmt.acodec ?: "none") != "none"
            val rawVideoBytes = estimateFormatBytes(fmt, durationSec)
            val totalBytes = when {
                rawVideoBytes > 0L && hasAudio -> rawVideoBytes
                rawVideoBytes > 0L && !hasAudio -> rawVideoBytes + bestAudioBytes
                fallbackSize > 0L -> fallbackSize
                else -> 0L
            }

            val label = when {
                h >= 2160 -> "4K Ultra HD (${h}p)"
                h >= 1440 -> "2K QHD (${h}p)"
                h >= 1080 -> "جودة كاملة 1080p HD"
                h >= 720 -> "جودة عالية 720p HD"
                h >= 480 -> "جودة متوسطة 480p"
                h >= 360 -> "جودة قياسية 360p"
                h > 0 -> "جودة منخفضة ${h}p"
                else -> fmt.formatNote?.takeIf { it.isNotBlank() } ?: "الجودة الأصلية (فيديو + صوت)"
            }

            result.add(
                mapOf(
                    "formatId" to fmtId,
                    "label" to label,
                    "extension" to "mp4",
                    "resolution" to if (h > 0) "${h}p" else "HD",
                    "sizeBytes" to totalBytes,
                    "isAudioOnly" to false,
                    "audioQuality" to "0"
                )
            )
        }

        if (result.none { it["isAudioOnly"] == false }) {
            result.add(
                mapOf(
                    "formatId" to "best",
                    "label" to "أفضل جودة متاحة (فيديو + صوت)",
                    "extension" to "mp4",
                    "resolution" to "Auto",
                    "sizeBytes" to fallbackSize,
                    "isAudioOnly" to false,
                    "audioQuality" to "0"
                )
            )
        }

        val bestAudioFormatId = audioFormats
            .maxByOrNull { estimateFormatBytes(it, durationSec) }
            ?.formatId ?: "bestaudio"

        val highAudioBytes = if (durationSec > 0) {
            ((320.0 * 1000.0 / 8.0) * durationSec).toLong()
        } else {
            bestAudioBytes
        }
        val standardAudioBytes = if (bestAudioBytes > 0L) {
            bestAudioBytes
        } else if (durationSec > 0) {
            ((128.0 * 1000.0 / 8.0) * durationSec).toLong()
        } else {
            0L
        }
        val saverAudioBytes = if (durationSec > 0) {
            ((64.0 * 1000.0 / 8.0) * durationSec).toLong()
        } else {
            (standardAudioBytes / 2L)
        }

        result.add(
            mapOf(
                "formatId" to bestAudioFormatId,
                "label" to "صوت فائق الجودة (320 kbps)",
                "extension" to "mp3",
                "resolution" to "320 kbps",
                "sizeBytes" to highAudioBytes,
                "isAudioOnly" to true,
                "audioQuality" to "0"
            )
        )
        result.add(
            mapOf(
                "formatId" to bestAudioFormatId,
                "label" to "صوت قياسي متوازن (128 kbps)",
                "extension" to "mp3",
                "resolution" to "128 kbps",
                "sizeBytes" to standardAudioBytes,
                "isAudioOnly" to true,
                "audioQuality" to "5"
            )
        )
        result.add(
            mapOf(
                "formatId" to bestAudioFormatId,
                "label" to "صوت موفّر للبيانات (64 kbps)",
                "extension" to "mp3",
                "resolution" to "64 kbps",
                "sizeBytes" to saverAudioBytes,
                "isAudioOnly" to true,
                "audioQuality" to "9"
            )
        )

        return result
    }

    private fun sanitizeFileName(name: String): String {
        val forbidden = charArrayOf('\\', '/', ':', '*', '?', '"', '<', '>', '|', '\n', '\r', '\t')
        val sb = StringBuilder()
        for (ch in name) {
            sb.append(if (ch in forbidden) '_' else ch)
        }
        val cleaned = sb.toString().trim()
        return if (cleaned.length > 70) cleaned.substring(0, 70) else cleaned
    }

    private fun parseFriendlyError(raw: String?): String {
        val msg = raw.orEmpty()
        return when {
            msg.contains("Unable to resolve host", ignoreCase = true) ||
                msg.contains("Failed to connect", ignoreCase = true) ||
                msg.contains("Network is unreachable", ignoreCase = true) ->
                "تعذر الاتصال بالإنترنت. تأكد من الشبكة وحاول مرة أخرى."
            msg.contains("Unsupported URL", ignoreCase = true) ->
                "هذا الرابط غير مدعوم أو لا يحتوي على فيديو مباشر."
            msg.contains("Private video", ignoreCase = true) ||
                msg.contains("Sign in", ignoreCase = true) ->
                "هذا الفيديو خاص أو يتطلب تسجيل الدخول."
            msg.contains("destroyed", ignoreCase = true) ||
                msg.contains("Interrupted", ignoreCase = true) ->
                "تم إلغاء التحميل."
            msg.isBlank() -> "حدث خطأ غير متوقع أثناء المعالجة."
            else -> "تعذر إتمام العملية: ${msg.lines().lastOrNull()?.take(140) ?: msg.take(140)}"
        }
    }
}
