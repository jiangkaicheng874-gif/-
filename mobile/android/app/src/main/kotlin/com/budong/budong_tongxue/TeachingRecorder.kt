package com.budong.budong_tongxue

import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/** Captures one bounded PCM clip in memory for the private LAN transcription endpoint. */
internal class TeachingRecorder(private val activity: FlutterActivity) {
    companion object {
        const val PERMISSION_REQUEST = 4217
        private const val SAMPLE_RATE = 16000
        private const val PCM_LIMIT = SAMPLE_RATE * 2 * 60
    }

    private var pendingPermission: MethodChannel.Result? = null
    private var clip: Clip? = null

    fun start(result: MethodChannel.Result) {
        if (pendingPermission != null || clip != null) {
            result.error("recording_busy", "已有录音正在处理。", null)
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            pendingPermission = result
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST)
            return
        }
        openMic(result)
    }

    fun permissionResult(granted: Boolean) {
        val result = pendingPermission ?: return
        pendingPermission = null
        if (granted) openMic(result)
        else result.error("recording_permission", "麦克风权限未授权。", null)
    }

    private fun openMic(result: MethodChannel.Result) {
        var mic: AudioRecord? = null
        try {
            val minimum = AudioRecord.getMinBufferSize(
                SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
            )
            check(minimum > 0)
            mic = AudioRecord(
                MediaRecorder.AudioSource.MIC, SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, maxOf(minimum * 2, 3200),
            )
            check(mic.state == AudioRecord.STATE_INITIALIZED)
            mic.startRecording()
            check(mic.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            val opened = Clip(mic)
            clip = opened
            Thread(opened::read, "teaching-mic").start()
            result.success(null)
        } catch (failure: RuntimeException) {
            mic?.release()
            result.error("recording_mic_unavailable", "无法打开麦克风。", null)
        }
    }

    fun status() = mapOf("level" to (clip?.level ?: 0.0), "full" to (clip?.full ?: false))

    fun finish(result: MethodChannel.Result) {
        val current = clip
        if (current == null) {
            result.error("recording_missing", "当前没有可转写的录音。", null)
            return
        }
        current.running = false
        Thread({
            val done = current.done.await(2, TimeUnit.SECONDS)
            val wav = if (done && current.size >= 6400) current.wav() else null
            activity.runOnUiThread {
                if (clip === current) clip = null
                when {
                    !done -> result.error("recording_timeout", "麦克风停止超时。", null)
                    wav == null -> result.error("recording_too_short", "录音过短，请说完一句再结束。", null)
                    else -> result.success(wav)
                }
            }
        }, "teaching-mic-result").start()
    }

    fun cancel() {
        pendingPermission?.error("recording_cancelled", "录音已取消。", null)
        pendingPermission = null
        val current = clip ?: return
        current.running = false
        Thread({
            current.done.await(2, TimeUnit.SECONDS)
            activity.runOnUiThread { if (clip === current) clip = null }
        }, "teaching-mic-cancel").start()
    }

    private class Clip(private val mic: AudioRecord) {
        private val pcm = ByteArray(PCM_LIMIT)
        val done = CountDownLatch(1)
        @Volatile var running = true
        @Volatile var full = false
        @Volatile var level = 0.0
        var size = 0
            private set

        fun read() {
            try {
                while (running && size < pcm.size) {
                    val position = size
                    val read = mic.read(pcm, position, minOf(3200, pcm.size - size))
                    if (read <= 0) break
                    size += read
                    var peak = 0
                    for (i in position until size - 1 step 2) {
                        val sample = ((pcm[i + 1].toInt() shl 8) or
                            (pcm[i].toInt() and 0xff))
                        peak = maxOf(peak, abs(sample))
                    }
                    level = (peak / 14000.0).coerceIn(0.0, 1.0)
                }
                full = size == pcm.size
            } finally {
                try {
                    mic.stop()
                } catch (_: IllegalStateException) {
                    // The recording may have been interrupted by Android.
                } finally {
                    mic.release()
                    done.countDown()
                }
            }
        }

        fun wav(): ByteArray = ByteBuffer.allocate(44 + size).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray())
            putInt(36 + size)
            put("WAVEfmt ".toByteArray())
            putInt(16)
            putShort(1)
            putShort(1)
            putInt(SAMPLE_RATE)
            putInt(SAMPLE_RATE * 2)
            putShort(2)
            putShort(16)
            put("data".toByteArray())
            putInt(size)
            put(pcm, 0, size)
        }.array()
    }
}
