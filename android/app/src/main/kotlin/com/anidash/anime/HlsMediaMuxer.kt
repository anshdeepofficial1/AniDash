package com.anidash.anime

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.abs

/**
 * Muxes a video elementary/container track and a separate audio track into a
 * single MPEG-4 container without re-encoding. Used for offline HLS streams
 * that deliver separate `#EXT-X-MEDIA:TYPE=AUDIO` renditions or split audio tracks.
 */
object HlsMediaMuxer {

    fun muxVideoAndAudio(
        videoPath: String,
        audioPath: String,
        outputPath: String,
    ) {
        val videoFile = File(videoPath)
        val audioFile = File(audioPath)
        val finalFile = File(outputPath)
        finalFile.parentFile?.mkdirs()
        val tempFile = File("$outputPath.muxing.mp4")
        if (tempFile.exists()) tempFile.delete()

        val videoExtractor = MediaExtractor()
        val audioExtractor = MediaExtractor()
        var muxer: MediaMuxer? = null

        try {
            videoExtractor.setDataSource(videoFile.absolutePath)
            val videoSrcTrack = selectTrackIndex(videoExtractor, "video/")
                ?: throw IllegalStateException("No video track found in $videoPath")
            videoExtractor.selectTrack(videoSrcTrack)
            val videoFormat = videoExtractor.getTrackFormat(videoSrcTrack)

            audioExtractor.setDataSource(audioFile.absolutePath)
            val audioSrcTrack = selectTrackIndex(audioExtractor, "audio/")
                ?: throw IllegalStateException("No audio track found in $audioPath")
            audioExtractor.selectTrack(audioSrcTrack)
            val audioFormat = audioExtractor.getTrackFormat(audioSrcTrack)

            val firstVideoPts = videoExtractor.sampleTime.takeIf { it >= 0L } ?: 0L
            val firstAudioPts = audioExtractor.sampleTime.takeIf { it >= 0L } ?: 0L
            // Keep shared PTS delta when tracks share a container clock (within 500ms,
            // e.g. B-frame CTS offset); otherwise rebase each track independently so
            // ADTS/M4A audio (0us) aligns with MPEG-TS video (e.g. 1.4s initial PCR).
            val sharedTimeline = abs(firstVideoPts - firstAudioPts) <= 500_000L
            val videoBasePts = if (sharedTimeline) minOf(firstVideoPts, firstAudioPts) else firstVideoPts
            val audioBasePts = if (sharedTimeline) minOf(firstVideoPts, firstAudioPts) else firstAudioPts

            val maxInput = maxOf(
                readIntFormatKey(videoFormat, MediaFormat.KEY_MAX_INPUT_SIZE, 2 * 1024 * 1024),
                readIntFormatKey(audioFormat, MediaFormat.KEY_MAX_INPUT_SIZE, 512 * 1024),
                2 * 1024 * 1024,
            )
            val buffer = ByteBuffer.allocateDirect(maxInput)

            muxer = MediaMuxer(tempFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val outVideoTrack = muxer.addTrack(videoFormat)
            val outAudioTrack = muxer.addTrack(audioFormat)
            muxer.start()

            val videoSamples = copySamples(
                extractor = videoExtractor,
                muxer = muxer,
                outTrackIndex = outVideoTrack,
                buffer = buffer,
                basePtsUs = videoBasePts,
            )
            val audioSamples = copySamples(
                extractor = audioExtractor,
                muxer = muxer,
                outTrackIndex = outAudioTrack,
                buffer = buffer,
                basePtsUs = audioBasePts,
            )
            if (videoSamples == 0 || audioSamples == 0) {
                throw IllegalStateException(
                    "Muxing produced empty track (videoSamples=$videoSamples, audioSamples=$audioSamples)",
                )
            }

            muxer.stop()
            muxer.release()
            muxer = null

            if (finalFile.exists()) finalFile.delete()
            if (!tempFile.renameTo(finalFile)) {
                tempFile.copyTo(finalFile, overwrite = true)
                tempFile.delete()
            }
        } catch (t: Throwable) {
            tempFile.delete()
            throw t
        } finally {
            try {
                muxer?.release()
            } catch (_: Throwable) {}
            try {
                videoExtractor.release()
            } catch (_: Throwable) {}
            try {
                audioExtractor.release()
            } catch (_: Throwable) {}
        }
    }

    private fun selectTrackIndex(extractor: MediaExtractor, mimePrefix: String): Int? {
        for (i in 0 until extractor.trackCount) {
            val format = extractor.getTrackFormat(i)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith(mimePrefix)) {
                return i
            }
        }
        return null
    }

    private fun readIntFormatKey(format: MediaFormat, key: String, fallback: Int): Int {
        return try {
            if (format.containsKey(key)) format.getInteger(key).coerceAtLeast(fallback) else fallback
        } catch (_: Throwable) {
            fallback
        }
    }

    private fun copySamples(
        extractor: MediaExtractor,
        muxer: MediaMuxer,
        outTrackIndex: Int,
        buffer: ByteBuffer,
        basePtsUs: Long,
    ): Int {
        val info = MediaCodec.BufferInfo()
        var written = 0
        while (true) {
            buffer.clear()
            val sampleSize = extractor.readSampleData(buffer, 0)
            if (sampleSize < 0) break

            val rawPts = extractor.sampleTime
            // Keep presentation order intact for B-frames; only clamp negative PTS
            // so MediaMuxer never throws on leading trim/PCR wrap offsets.
            val normalizedPts = if (rawPts < 0L) 0L else (rawPts - basePtsUs).coerceAtLeast(0L)

            info.offset = 0
            info.size = sampleSize
            info.presentationTimeUs = normalizedPts
            @Suppress("WrongConstant")
            info.flags = extractor.sampleFlags
            muxer.writeSampleData(outTrackIndex, buffer, info)
            written++
            extractor.advance()
        }
        return written
    }
}
