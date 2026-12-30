package com.lafanga.lafanga_app

import android.content.Context
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

data class MobileConfig(
    val serverUrl: String,
    val relayKey: String,
    val profileId: String,
    val deviceId: String,
    val deviceToken: String,
    val deviceName: String,
    val enabled: Boolean,
) {
    val paired: Boolean
        get() = serverUrl.isNotBlank() && profileId.isNotBlank() && deviceToken.isNotBlank()
}

object MobileOtpStore {
    private const val PREFS = "lafanga_mobile_prefs"
    private const val KEY_SERVER_URL = "server_url"
    private const val KEY_RELAY_KEY = "relay_key"
    private const val KEY_PROFILE_ID = "profile_id"
    private const val KEY_DEVICE_ID = "device_id"
    private const val KEY_DEVICE_TOKEN = "device_token"
    private const val KEY_DEVICE_NAME = "device_name"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_LOGS = "logs"
    private const val KEY_SEEN_SMS = "seen_sms"
    private const val MAX_LOGS = 25
    private const val MAX_SEEN = 20

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun defaultDeviceName(): String {
        val manufacturer = Build.MANUFACTURER?.trim().orEmpty()
        val model = Build.MODEL?.trim().orEmpty()
        val combined = listOf(manufacturer, model)
            .filter { it.isNotEmpty() }
            .joinToString(" ")
            .replace(Regex("\\s+"), " ")
        return combined.take(60).ifBlank { "Android phone" }
    }

    fun config(context: Context): MobileConfig {
        val p = prefs(context)
        return MobileConfig(
            serverUrl = p.getString(KEY_SERVER_URL, "").orEmpty().trim().trimEnd('/'),
            relayKey = p.getString(KEY_RELAY_KEY, "").orEmpty().trim(),
            profileId = p.getString(KEY_PROFILE_ID, "").orEmpty().trim(),
            deviceId = p.getString(KEY_DEVICE_ID, "").orEmpty().trim(),
            deviceToken = p.getString(KEY_DEVICE_TOKEN, "").orEmpty().trim(),
            deviceName = p.getString(KEY_DEVICE_NAME, "").orEmpty().trim()
                .ifBlank { defaultDeviceName() },
            enabled = p.getBoolean(KEY_ENABLED, true),
        )
    }

    fun savePairing(
        context: Context,
        serverUrl: String,
        relayKey: String,
        profileId: String,
        deviceId: String,
        deviceToken: String,
        deviceName: String,
    ) {
        val cleanUrl = serverUrl.trim().trimEnd('/')
        val cleanName = deviceName.trim().take(60).ifBlank { defaultDeviceName() }
        prefs(context).edit()
            .putString(KEY_SERVER_URL, cleanUrl)
            .putString(KEY_RELAY_KEY, relayKey.trim())
            .putString(KEY_PROFILE_ID, profileId.trim())
            .putString(KEY_DEVICE_ID, deviceId.trim())
            .putString(KEY_DEVICE_TOKEN, deviceToken.trim())
            .putString(KEY_DEVICE_NAME, cleanName)
            .putBoolean(KEY_ENABLED, true)
            .apply()
        addLog(context, true, "Paired with bridge")
    }

    fun disconnect(context: Context) {
        prefs(context).edit()
            .remove(KEY_SERVER_URL)
            .remove(KEY_RELAY_KEY)
            .remove(KEY_PROFILE_ID)
            .remove(KEY_DEVICE_ID)
            .remove(KEY_DEVICE_TOKEN)
            .putBoolean(KEY_ENABLED, false)
            .apply()
        addLog(context, false, "Phone disconnected")
    }

    fun setEnabled(context: Context, enabled: Boolean) {
        prefs(context).edit().putBoolean(KEY_ENABLED, enabled).apply()
    }

    private fun isoNow(): String {
        val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        return format.format(Date())
    }

    fun addLog(context: Context, ok: Boolean, text: String) {
        val p = prefs(context)
        val array = try {
            JSONArray(p.getString(KEY_LOGS, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        val next = JSONArray()
        next.put(
            JSONObject().apply {
                put("at", isoNow())
                put("ok", ok)
                put("text", text.take(160))
            },
        )
        for (i in 0 until minOf(array.length(), MAX_LOGS - 1)) {
            array.optJSONObject(i)?.let { next.put(it) }
        }
        p.edit().putString(KEY_LOGS, next.toString()).apply()
    }

    fun getLogs(context: Context): List<Map<String, Any>> {
        val raw = prefs(context).getString(KEY_LOGS, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            return emptyList()
        }
        val result = ArrayList<Map<String, Any>>()
        for (i in 0 until array.length()) {
            val item = array.optJSONObject(i) ?: continue
            result.add(
                mapOf(
                    "at" to item.optString("at"),
                    "ok" to item.optBoolean("ok"),
                    "text" to item.optString("text"),
                ),
            )
        }
        return result
    }

    fun clearLogs(context: Context) {
        prefs(context).edit().remove(KEY_LOGS).apply()
    }

    /** Returns true if this SMS fingerprint was already processed recently. */
    fun isDuplicateSms(context: Context, fingerprint: String): Boolean {
        val p = prefs(context)
        val array = try {
            JSONArray(p.getString(KEY_SEEN_SMS, "[]") ?: "[]")
        } catch (_: Exception) {
            JSONArray()
        }
        for (i in 0 until array.length()) {
            if (array.optString(i) == fingerprint) return true
        }
        val next = JSONArray()
        next.put(fingerprint)
        for (i in 0 until minOf(array.length(), MAX_SEEN - 1)) {
            next.put(array.optString(i))
        }
        p.edit().putString(KEY_SEEN_SMS, next.toString()).apply()
        return false
    }
}
