package com.lafanga.lafanga_app

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.sin

/**
 * Distinct generated tones for phone pairing, network/IP changes and
 * disconnect/removal alerts. No audio files or extra permissions are needed.
 */
object SoundPlayer {
    private data class Note(val frequency: Double, val durationMs: Int)

    private val executor = Executors.newSingleThreadExecutor()

    fun play(@Suppress("UNUSED_PARAMETER") context: Context, kind: String) {
        executor.execute {
            try {
                val notes = when (kind) {
                    "paired" -> listOf(
                        Note(523.25, 120),
                        Note(659.25, 120),
                        Note(783.99, 120),
                        Note(1046.50, 190),
                    )
                    "network" -> listOf(
                        Note(987.77, 110),
                        Note(1318.51, 110),
                        Note(987.77, 110),
                        Note(1318.51, 170),
                    )
                    "disconnected", "removed" -> listOf(
                        Note(440.00, 170),
                        Note(329.63, 170),
                        Note(220.00, 280),
                    )
                    else -> listOf(Note(659.25, 140), Note(880.00, 190))
                }
                playSequence(notes)
            } catch (_: Exception) {
                // Sound feedback is best effort and must never break app state.
            }
        }
    }

    private fun playSequence(notes: List<Note>) {
        val sampleRate = 24000
        val gapSamples = sampleRate * 40 / 1000
        val totalSamples = notes.sumOf { it.durationMs * sampleRate / 1000 + gapSamples }
        val pcm = ShortArray(totalSamples)
        var position = 0
        for (note in notes) {
            val count = note.durationMs * sampleRate / 1000
            for (i in 0 until count) {
                val time = i.toDouble() / sampleRate
                val progress = i.toDouble() / count.coerceAtLeast(1)
                val fadeIn = min(1.0, progress / 0.08)
                val fadeOut = min(1.0, (1.0 - progress) / 0.16)
                val amplitude = 0.55 * fadeIn * fadeOut
                val sample = sin(2.0 * PI * note.frequency * time) * amplitude
                pcm[position++] = (sample * Short.MAX_VALUE).toInt().toShort()
            }
            position += min(gapSamples, pcm.size - position)
        }
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setBufferSizeInBytes(pcm.size * 2)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build()
        try {
            track.write(pcm, 0, pcm.size)
            track.play()
            Thread.sleep((pcm.size * 1000L / sampleRate) + 120L)
        } finally {
            try {
                track.stop()
            } catch (_: Exception) {
            }
            track.release()
        }
    }
}
