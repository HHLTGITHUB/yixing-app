package com.yixing.app

import android.graphics.Bitmap
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

// 单队列读本机视频，元数据与封面不创建常驻播放器或读取网络地址
class VideoMediaBridge(messenger: BinaryMessenger) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "com.yixing.app/video-media")
    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "inspect" && call.method != "cover") {
                result.notImplemented()
            } else {
                worker.execute {
                    try {
                        val path = call.argument<String>("path") ?: throw IllegalArgumentException()
                        require(File(path).isFile && !path.contains("://"))
                        val metadata = inspect(path, call.method == "inspect")
                        val value = if (call.method == "inspect") metadata else {
                            val edge = (call.argument<Number>("maxEdge")?.toInt() ?: 384).coerceIn(1, 384)
                            val retriever = MediaMetadataRetriever()
                            try {
                                retriever.setDataSource(path)
                                val bitmap = frame(retriever, metadata, edge)
                                try {
                                    ByteArrayOutputStream().use { output ->
                                        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output))
                                        output.toByteArray()
                                    }
                                } finally { bitmap.recycle() }
                            } finally { retriever.release() }
                        }
                        main.post { result.success(value) }
                    } catch (_: VideoDimensionsException) {
                        main.post { result.error("dimensions_too_large", "视频尺寸超出本批上限", null) }
                    } catch (_: UnsupportedOperationException) {
                        main.post { result.error("format_unsupported", "视频格式或解码能力暂不支持", null) }
                    } catch (_: Exception) {
                        main.post { result.error("video_invalid", "视频无法读取", null) }
                    }
                }
            }
        }
    }

    private fun inspect(path: String, validateFrames: Boolean): Map<String, Any> {
        val extractor = MediaExtractor()
        val retriever = MediaMetadataRetriever()
        try {
            extractor.setDataSource(path)
            var video: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/")) {
                    if (video != null || mime != "video/avc" || MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(format) == null) throw UnsupportedOperationException()
                    video = format
                } else if (mime.startsWith("audio/")) {
                    if (mime != "audio/mp4a-latm" || MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(format) == null) throw UnsupportedOperationException()
                }
            }
            val format = video ?: throw IllegalArgumentException()
            val width = format.getInteger(MediaFormat.KEY_WIDTH)
            val height = format.getInteger(MediaFormat.KEY_HEIGHT)
            // 解码前限制像素，API 24～26 的非缩放读取仍有明确内存上界
            if (width !in 1..1920 || height !in 1..1920 || width.toLong() * height > 2073600) throw VideoDimensionsException()
            retriever.setDataSource(path)
            val duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: throw IllegalArgumentException()
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toInt() ?: 0
            require(duration > 0 && rotation in listOf(0, 90, 180, 270))
            val metadata = mapOf("durationMs" to duration, "width" to width, "height" to height, "rotation" to rotation, "codec" to "h264")
            if (validateFrames && duration <= 60000) {
                frame(retriever, metadata, 256).recycle()
                // 末端也必须有实际可解码画面，验证解码与封面同样限制像素
                frame(retriever, metadata, 256, (duration - 1) * 1000).recycle()
            }
            return metadata
        } finally {
            extractor.release()
            retriever.release()
        }
    }

    private fun frame(retriever: MediaMetadataRetriever, metadata: Map<String, Any>, edge: Int, timeUs: Long = 0): Bitmap {
        val rotation = metadata["rotation"] as Int
        val width = metadata[if (rotation == 90 || rotation == 270) "height" else "width"] as Int
        val height = metadata[if (rotation == 90 || rotation == 270) "width" else "height"] as Int
        val scale = minOf(1.0, edge.toDouble() / maxOf(width, height))
        val targetWidth = maxOf(1, (width * scale).toInt())
        val targetHeight = maxOf(1, (height * scale).toInt())
        if (Build.VERSION.SDK_INT >= 27) return retriever.getScaledFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, targetWidth, targetHeight) ?: throw IllegalArgumentException()
        val original = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) ?: throw IllegalArgumentException()
        val scaled = Bitmap.createScaledBitmap(original, targetWidth, targetHeight, true)
        if (scaled !== original) original.recycle()
        return scaled
    }

    fun close() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }
    private class VideoDimensionsException : RuntimeException()
}
