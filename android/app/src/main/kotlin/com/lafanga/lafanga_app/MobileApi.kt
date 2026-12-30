package com.lafanga.lafanga_app

import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

data class HeartbeatResult(
    val ok: Boolean,
    val httpCode: Int,
    val pendingPurpose: String?,
    val pendingChannel: String?,
    val runActive: Boolean,
    val error: String?,
    val serverUrl: String? = null,
)

data class OtpDeliveryResult(
    val ok: Boolean,
    val httpCode: Int,
    val purpose: String?,
    val error: String?,
)

object MobileApi {
    private const val CONNECT_TIMEOUT_MS = 2500
    private const val READ_TIMEOUT_MS = 3500

    private data class RawResponse(
        val code: Int,
        val body: String,
        val error: String?,
    )

    fun heartbeat(config: MobileConfig, test: Boolean = false): HeartbeatResult {
        if (!config.paired) {
            return HeartbeatResult(false, 0, null, null, false, "Phone is not paired")
        }
        val response = request(
            url = "${config.serverUrl}/api/mobile/heartbeat",
            token = config.deviceToken,
            payload = JSONObject().apply {
                put("deviceName", config.deviceName)
                put("platform", "android")
                if (test) put("test", true)
            }.toString(),
            relayKey = config.relayKey,
        )
        if (response.code !in 200..299) {
            return HeartbeatResult(
                false,
                response.code,
                null,
                null,
                false,
                responseError(response),
            )
        }
        return try {
            val json = JSONObject(response.body)
            val pending = json.optJSONObject("pendingOtp")
            HeartbeatResult(
                ok = json.optBoolean("ok", true),
                httpCode = response.code,
                pendingPurpose = pending?.optString("purpose")?.takeIf { it.isNotBlank() },
                pendingChannel = pending?.optString("channel")?.takeIf { it.isNotBlank() },
                runActive = json.optBoolean("runActive", false),
                error = null,
                serverUrl = json.optString("serverUrl")
                    .trim()
                    .trimEnd('/')
                    .takeIf { it.isNotBlank() },
            )
        } catch (_: Exception) {
            HeartbeatResult(false, response.code, null, null, false, "Invalid response from bridge")
        }
    }

    fun unpair(config: MobileConfig): Boolean {
        if (!config.paired) return true
        val response = request(
            url = "${config.serverUrl}/api/mobile/unpair",
            token = config.deviceToken,
            payload = "{}",
            relayKey = config.relayKey,
        )
        return response.code in 200..299 || response.code == 401
    }

    fun sendOtp(
        config: MobileConfig,
        code: String,
        purpose: String?,
        channel: String?,
    ): OtpDeliveryResult {
        if (!config.paired) {
            return OtpDeliveryResult(false, 0, null, "Phone is not paired")
        }
        val payload = JSONObject().apply {
            put("code", code)
            put("source", "sms")
            put("receivedAt", System.currentTimeMillis())
            if (!purpose.isNullOrBlank()) put("purpose", purpose)
            if (!channel.isNullOrBlank()) put("channel", channel)
        }
        val response = request(
            url = "${config.serverUrl}/api/mobile/otp",
            token = config.deviceToken,
            payload = payload.toString(),
            relayKey = config.relayKey,
        )
        if (response.code !in 200..299) {
            return OtpDeliveryResult(
                false,
                response.code,
                null,
                responseError(response),
            )
        }
        return try {
            val json = JSONObject(response.body)
            OtpDeliveryResult(
                ok = json.optBoolean("ok", false) && json.optBoolean("delivered", false),
                httpCode = response.code,
                purpose = json.optString("purpose").takeIf { it.isNotBlank() },
                error = null,
            )
        } catch (_: Exception) {
            OtpDeliveryResult(false, response.code, null, "Invalid response from bridge")
        }
    }

    private fun responseError(response: RawResponse): String {
        if (response.error != null) return response.error
        val detail = try {
            JSONObject(response.body).optString("error").takeIf { it.isNotBlank() }
        } catch (_: Exception) {
            null
        }
        return when {
            detail != null -> detail
            response.code == 401 ->
                "Pairing was removed. Pair the phone again from the extension."
            response.code == 409 -> "No OTP is being requested right now."
            response.code == 0 -> "Could not reach the bridge"
            else -> "Bridge error (HTTP ${response.code})"
        }
    }

    private fun request(
        url: String,
        token: String,
        payload: String,
        relayKey: String,
    ): RawResponse {
        if (relayKey.isNotBlank()) {
            val response = MobileRelayHttp.postJson(
                url,
                token,
                payload,
                relayKey,
            )
            return RawResponse(
                response.first,
                response.second,
                response.second.takeIf { response.first == 0 },
            )
        }
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                useCaches = false
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                setRequestProperty("Accept", "application/json")
                setRequestProperty("Authorization", "Bearer $token")
            }
            OutputStreamWriter(connection.outputStream, Charsets.UTF_8).use {
                it.write(payload)
            }
            val code = connection.responseCode
            val body = try {
                (if (code in 200..299) connection.inputStream else connection.errorStream)
                    ?.bufferedReader(Charsets.UTF_8)
                    ?.use { it.readText() }
                    .orEmpty()
            } catch (_: Exception) {
                ""
            }
            RawResponse(code, body, null)
        } catch (e: Exception) {
            RawResponse(0, "", e.message ?: "Could not reach the bridge")
        } finally {
            connection?.disconnect()
        }
    }
}
