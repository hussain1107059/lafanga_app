package com.lafanga.lafanga_app

import android.os.SystemClock
import android.util.Base64
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.security.SecureRandom
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

object MobileRelayHttp {
    private const val CONNECT_TIMEOUT_MS = 2000
    private const val READ_TIMEOUT_MS = 1800
    private const val REQUEST_TIMEOUT_MS = 4500L

    fun isValidKey(key: String): Boolean = try {
        decodeKey(key).size == 32
    } catch (_: Exception) {
        false
    }

    fun postJson(
        endpoint: String,
        token: String?,
        payload: String,
        key: String,
    ): Pair<Int, String> {
        return try {
            val endpointUrl = URL(endpoint)
            if (
                endpointUrl.protocol != "https" ||
                endpointUrl.host.isNullOrBlank() ||
                endpointUrl.userInfo != null ||
                endpointUrl.query != null ||
                endpointUrl.ref != null
            ) {
                return 0 to "The mobile relay must use HTTPS."
            }
            val basePath = endpointUrl.path.substringBefore("/api/mobile/")
            val apiPath = endpointUrl.path.removePrefix(basePath)
            if (
                !RELAY_BASE_PATH.matches(basePath) ||
                apiPath !in ALLOWED_API_PATHS
            ) {
                return 0 to "Invalid mobile relay URL."
            }
            val requestId = UUID.randomUUID().toString()
            val request = JSONObject().apply {
                put("path", apiPath)
                put("requestId", requestId)
                put("token", token.orEmpty())
                put("body", payload)
            }
            val envelope = encrypt(key, request.toString())
            val submitted = performRequest(
                endpoint,
                "POST",
                envelope.toString(),
                requestId,
            )
            if (submitted.first != 202) return submitted

            val responseUrl = URL(
                endpointUrl.protocol,
                endpointUrl.host,
                endpointUrl.port,
                "$basePath/response/$requestId",
            ).toString()
            val deadline = SystemClock.elapsedRealtime() + REQUEST_TIMEOUT_MS
            while (SystemClock.elapsedRealtime() < deadline) {
                Thread.sleep(500)
                val polled = performRequest(responseUrl, "GET", null)
                if (polled.first == 202) continue
                if (polled.first != 200) return polled
                val result = decrypt(
                    key,
                    JSONObject(polled.second).getJSONObject("envelope"),
                )
                if (result.optString("requestId") != requestId) {
                    return 502 to """{"ok":false,"error":"Relay response did not match this request."}"""
                }
                val status = result.optInt("status", 502)
                val body = result.optString("body")
                if (status !in 100..599) {
                    return 502 to """{"ok":false,"error":"Invalid bridge response."}"""
                }
                return status to body
            }
            0 to """{"ok":false,"error":"Timed out waiting for the PC bridge through the relay."}"""
        } catch (error: Exception) {
            0 to (error.message ?: "Could not reach the mobile relay.")
        }
    }

    private fun encrypt(key: String, plaintext: String): JSONObject {
        val nonce = ByteArray(12)
        SecureRandom().nextBytes(nonce)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.ENCRYPT_MODE,
            SecretKeySpec(decodeKey(key), "AES"),
            GCMParameterSpec(128, nonce),
        )
        val ciphertext = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        return JSONObject().apply {
            put("version", 1)
            put("nonce", encodeBase64(nonce))
            put("ciphertext", encodeBase64(ciphertext))
        }
    }

    private fun decrypt(key: String, envelope: JSONObject): JSONObject {
        if (envelope.optInt("version", -1) != 1) {
            throw IllegalArgumentException("Unsupported relay envelope.")
        }
        val nonce = decodeBase64(envelope.getString("nonce"))
        val ciphertext = decodeBase64(envelope.getString("ciphertext"))
        if (nonce.size != 12 || ciphertext.size < 16) {
            throw IllegalArgumentException("Invalid relay envelope.")
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            SecretKeySpec(decodeKey(key), "AES"),
            GCMParameterSpec(128, nonce),
        )
        return JSONObject(String(cipher.doFinal(ciphertext), Charsets.UTF_8))
    }

    private fun decodeKey(key: String): ByteArray = decodeBase64(key)

    private fun encodeBase64(value: ByteArray): String =
        Base64.encodeToString(value, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)

    private fun decodeBase64(value: String): ByteArray =
        Base64.decode(value, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)

    private fun performRequest(
        endpoint: String,
        method: String,
        payload: String?,
        requestId: String? = null,
    ): Pair<Int, String> {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = method
                connectTimeout = CONNECT_TIMEOUT_MS
                readTimeout = READ_TIMEOUT_MS
                useCaches = false
                setRequestProperty("Accept", "application/json")
                if (requestId != null) {
                    setRequestProperty("X-Lafanga-Request-Id", requestId)
                }
                if (payload != null) {
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json; charset=utf-8")
                }
            }
            if (payload != null) {
                OutputStreamWriter(connection.outputStream, Charsets.UTF_8).use {
                    it.write(payload)
                }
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
            code to body
        } finally {
            connection?.disconnect()
        }
    }

    private val REQUEST_ID = Regex(
        "^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$",
        RegexOption.IGNORE_CASE,
    )
    private val RELAY_BASE_PATH = Regex("^/relay/v1/[A-Za-z0-9_-]{32}$")
    private val ALLOWED_API_PATHS = setOf(
        "/api/mobile/pair",
        "/api/mobile/heartbeat",
        "/api/mobile/otp",
        "/api/mobile/unpair",
    )
}
