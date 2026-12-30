package com.lafanga.lafanga_app

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * In-memory view of the last OTP SMS codes this phone received and what
 * happened when they were forwarded to the paired PC bridge. This is shown
 * only in the app UI so the user can compare the SMS code with what was
 * forwarded; it is never persisted, logged, or sent anywhere except the
 * normal OTP delivery request.
 */
object OtpTrace {
    private const val MAX_ENTRIES = 12
    private val entries = ArrayDeque<OtpTraceEntry>()
    private var nextId = 1L

    @Volatile
    var listener: (() -> Unit)? = null

    data class OtpTraceEntry(
        val id: Long,
        val at: String,
        val code: String,
        val purpose: String?,
        val channel: String?,
        val simLabel: String,
        val forwarded: Boolean,
        val status: String,
        val detail: String,
    )

    private fun nowIso(): String {
        val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        return format.format(Date())
    }

    fun record(
        code: String,
        purpose: String?,
        channel: String?,
        simLabel: String,
        forwarded: Boolean,
        status: String,
        detail: String,
    ): OtpTraceEntry {
        val entry = synchronized(this) {
            val next = OtpTraceEntry(
                id = nextId++,
                at = nowIso(),
                code = code,
                purpose = purpose,
                channel = channel,
                simLabel = simLabel.take(80),
                forwarded = forwarded,
                status = status,
                detail = detail.take(180),
            )
            entries.addFirst(next)
            while (entries.size > MAX_ENTRIES) entries.removeLast()
            next
        }
        notifyChanged()
        return entry
    }

    @Synchronized
    fun snapshot(): List<Map<String, Any?>> =
        entries.map { entry ->
            mapOf(
                "id" to entry.id,
                "at" to entry.at,
                "code" to entry.code,
                "purpose" to entry.purpose,
                "channel" to entry.channel,
                "simLabel" to entry.simLabel,
                "forwarded" to entry.forwarded,
                "status" to entry.status,
                "detail" to entry.detail,
            )
        }

    fun clear() {
        synchronized(this) { entries.clear() }
        notifyChanged()
    }

    fun notifyChanged() {
        try {
            listener?.invoke()
        } catch (_: Exception) {
            // UI refresh is best-effort and must never break SMS handling.
        }
    }
}
