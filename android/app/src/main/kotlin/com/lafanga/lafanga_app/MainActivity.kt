package com.lafanga.lafanga_app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

class MainActivity : FlutterActivity() {
    private val channelName = "com.lafanga.lafanga_app/mobile_otp"
    private val requestCodePermissions = 4791
    private var channel: MethodChannel? = null
    private var pendingPairLink: String? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val otpTraceListener: () -> Unit = {
        mainHandler.post {
            channel?.invokeMethod("otpTraceChanged", buildState())
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingLink(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingLink(intent)
    }

    private fun handleIncomingLink(intent: Intent?) {
        val dataString = intent?.dataString?.trim().orEmpty()
        if (dataString.isBlank()) return
        if (!dataString.startsWith("lafanga://", ignoreCase = true)) return
        pendingPairLink = dataString
        val currentChannel = channel ?: return
        mainHandler.post { currentChannel.invokeMethod("pairingLink", dataString) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = methodChannel
        OtpTrace.listener = otpTraceListener
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getState" -> result.success(buildState())
                "getPendingLink" -> {
                    val link = pendingPairLink
                    pendingPairLink = null
                    result.success(link)
                }
                "previewPairingLink" -> {
                    val link = call.argument<String>("link").orEmpty()
                    result.success(previewLink(link))
                }
                "pair" -> {
                    val link = call.argument<String>("link").orEmpty()
                    val parsed = parseLink(link)
                    if (
                        parsed != null &&
                        parsed["relayKey"].isNullOrBlank() &&
                        !hasLocalNetworkPermission()
                    ) {
                        requestPermissions(
                            arrayOf(ACCESS_LOCAL_NETWORK_PERMISSION),
                            requestCodePermissions,
                        )
                        result.success(
                            mapOf(
                                "ok" to false,
                                "error" to "Allow Local network access, then scan the QR code again.",
                            ),
                        )
                    } else {
                        val deviceName = call.argument<String>("deviceName").orEmpty()
                        runInBackground(
                            onError = { message ->
                                result.success(mapOf("ok" to false, "error" to message))
                            },
                        ) {
                            result.success(pairWithLink(link, deviceName))
                        }
                    }
                }
                "testConnection" -> {
                    val manual = call.argument<Boolean>("manual") ?: false
                    runInBackground(
                        onError = { message ->
                            val config = MobileOtpStore.config(this)
                            val net = NetworkHelper.snapshot(this)
                            result.success(
                                mapOf(
                                    "ok" to false,
                                    "httpCode" to 0,
                                    "pendingPurpose" to null,
                                    "pendingChannel" to null,
                                    "runActive" to false,
                                    "error" to message,
                                    "serverUrl" to config.serverUrl,
                                    "phoneIp" to net.ip,
                                    "networkType" to net.networkType,
                                ),
                            )
                        },
                    ) {
                        val config = MobileOtpStore.config(this)
                        val heartbeat = MobileApi.heartbeat(config, test = manual)
                        val net = NetworkHelper.snapshot(this)
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "ok" to heartbeat.ok,
                                    "httpCode" to heartbeat.httpCode,
                                    "pendingPurpose" to heartbeat.pendingPurpose,
                                    "pendingChannel" to heartbeat.pendingChannel,
                                    "runActive" to heartbeat.runActive,
                                    "error" to heartbeat.error,
                                    "serverUrl" to (heartbeat.serverUrl ?: config.serverUrl),
                                    "phoneIp" to net.ip,
                                    "networkType" to net.networkType,
                                ),
                            )
                        }
                    }
                }
                "playTone" -> {
                    val kind = call.argument<String>("kind").orEmpty()
                    SoundPlayer.play(this, kind)
                    result.success(null)
                }
                "disconnect" -> {
                    val config = MobileOtpStore.config(this)
                    runInBackground(
                        onError = {
                            MobileOtpStore.disconnect(this)
                            OtpTrace.clear()
                            result.success(buildState())
                        },
                    ) {
                        if (config.paired) {
                            try {
                                MobileApi.unpair(config)
                            } catch (_: Exception) {
                                // Best effort: local disconnect still proceeds offline.
                            }
                        }
                        MobileOtpStore.disconnect(this)
                        OtpTrace.clear()
                        mainHandler.post { result.success(buildState()) }
                    }
                }
                "setEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    MobileOtpStore.setEnabled(this, enabled)
                    result.success(buildState())
                }
                "setDeviceName" -> {
                    val name = call.argument<String>("name").orEmpty().trim().take(60)
                    if (name.isNotEmpty()) {
                        getSharedPreferences("lafanga_mobile_prefs", MODE_PRIVATE)
                            .edit()
                            .putString("device_name", name)
                            .apply()
                    }
                    result.success(buildState())
                }
                "requestPermissions" -> {
                    val needed = ArrayList<String>()
                    if (!hasSmsPermission()) needed.add(Manifest.permission.RECEIVE_SMS)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        !hasNotificationPermission()
                    ) {
                        needed.add(Manifest.permission.POST_NOTIFICATIONS)
                    }
                    if (needed.isNotEmpty()) {
                        requestPermissions(needed.toTypedArray(), requestCodePermissions)
                    }
                    result.success(buildState())
                }
                "openSettings" -> {
                    try {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:$packageName"),
                        )
                        startActivity(intent)
                    } catch (_: Exception) {
                        // Ignore; user can open settings manually.
                    }
                    result.success(null)
                }
                "clearLogs" -> {
                    MobileOtpStore.clearLogs(this)
                    result.success(buildState())
                }
                "clearOtpTrace" -> {
                    OtpTrace.clear()
                    result.success(buildState())
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        if (OtpTrace.listener === otpTraceListener) {
            OtpTrace.listener = null
        }
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == requestCodePermissions) {
            channel?.invokeMethod("permissionsChanged", buildState())
        }
    }

    private fun runInBackground(
        onError: (String) -> Unit,
        block: () -> Unit,
    ) {
        Thread {
            try {
                block()
            } catch (error: Exception) {
                mainHandler.post {
                    onError(error.message ?: "Unexpected error")
                }
            }
        }.start()
    }

    private fun hasSmsPermission(): Boolean =
        checkSelfPermission(Manifest.permission.RECEIVE_SMS) ==
            PackageManager.PERMISSION_GRANTED

    companion object {
        private const val ACCESS_LOCAL_NETWORK_PERMISSION =
            "android.permission.ACCESS_LOCAL_NETWORK"
    }

    private fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun hasLocalNetworkPermission(): Boolean {
        if (Build.VERSION.SDK_INT < 37) return true
        return checkSelfPermission(ACCESS_LOCAL_NETWORK_PERMISSION) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun buildState(): Map<String, Any?> {
        val config = MobileOtpStore.config(this)
        val net = NetworkHelper.snapshot(this)
        return mapOf(
            "paired" to config.paired,
            "enabled" to config.enabled,
            "relayMode" to config.relayKey.isNotBlank(),
            "serverUrl" to config.serverUrl,
            "profileId" to config.profileId,
            "deviceId" to config.deviceId,
            "deviceName" to config.deviceName,
            "phoneIp" to net.ip,
            "networkType" to net.networkType,
            "smsPermission" to hasSmsPermission(),
            "notificationPermission" to hasNotificationPermission(),
            "localNetworkPermission" to hasLocalNetworkPermission(),
            "logs" to MobileOtpStore.getLogs(this),
            "otpTrace" to OtpTrace.snapshot(),
        )
    }

    private fun parseLink(link: String): Map<String, String>? {
        val raw = link.trim()
        if (raw.isEmpty()) return null
        val schemeIndex = raw.indexOf("lafanga://", ignoreCase = true)
        if (schemeIndex < 0) return null
        val uri = try {
            Uri.parse(raw.substring(schemeIndex))
        } catch (_: Exception) {
            return null
        }
        if (!uri.scheme.equals("lafanga", ignoreCase = true)) return null
        if (!uri.host.equals("pair", ignoreCase = true)) return null
        val url = uri.getQueryParameter("url")?.trim()?.trimEnd('/').orEmpty()
        val token = uri.getQueryParameter("token")?.trim().orEmpty()
        val profileId = uri.getQueryParameter("profileId")?.trim().orEmpty()
        val relayKey = uri.getQueryParameter("key")?.trim().orEmpty()
        if (!url.startsWith("http://") && !url.startsWith("https://")) return null
        if (token.length < 10 || token.length > 300) return null
        if (profileId.length > 120) return null
        if (relayKey.isNotBlank()) {
            val relayUri = Uri.parse(url)
            if (
                !url.startsWith("https://") ||
                relayUri.host.isNullOrBlank() ||
                !relayUri.userInfo.isNullOrBlank() ||
                !relayUri.query.isNullOrBlank() ||
                !relayUri.fragment.isNullOrBlank() ||
                !MobileRelayHttp.isValidKey(relayKey) ||
                !Regex("^/relay/v1/[A-Za-z0-9_-]{32}$").matches(relayUri.path.orEmpty())
            ) {
                return null
            }
        }
        return mapOf(
            "serverUrl" to url,
            "token" to token,
            "profileId" to profileId,
            "relayKey" to relayKey,
        )
    }

    private fun previewLink(link: String): Map<String, Any?> {
        val parsed = parseLink(link)
            ?: return mapOf(
                "ok" to false,
                "error" to "Invalid pairing link. Copy the QR link again from the extension.",
            )
        return mapOf(
            "ok" to true,
            "relayMode" to !parsed["relayKey"].isNullOrBlank(),
            "serverUrl" to parsed["serverUrl"],
            "profileId" to parsed["profileId"],
            "tokenLength" to (parsed["token"]?.length ?: 0),
        )
    }

    private fun pairWithLink(link: String, preferredName: String): Map<String, Any?> {
        val parsed = parseLink(link)
            ?: return mapOf(
                "ok" to false,
                "error" to "Invalid pairing link. Copy the QR link again from the extension.",
            )
        val serverUrl = parsed["serverUrl"]!!
        val token = parsed["token"]!!
        val profileId = parsed["profileId"].orEmpty()
        val deviceName = preferredName.trim().take(60)
            .ifBlank { MobileOtpStore.defaultDeviceName() }
        val payload = JSONObject().apply {
            put("token", token)
            if (profileId.isNotBlank()) put("profileId", profileId)
            put("deviceName", deviceName)
            put("platform", "android")
        }
        val response = postJson(
            "$serverUrl/api/mobile/pair",
            token,
            payload.toString(),
            parsed["relayKey"],
        )
        if (response.first !in 200..299) {
            val message = responseError(response.first, response.second)
            MobileOtpStore.addLog(this, false, "Pairing failed: $message")
            return mapOf("ok" to false, "error" to message)
        }
        return try {
            val json = JSONObject(response.second)
            val deviceToken = json.optString("deviceToken")
            val deviceId = json.optString("deviceId")
            val resultProfile = json.optString("profileId").ifBlank { profileId }
            if (deviceToken.isBlank() || deviceId.isBlank()) {
                return mapOf(
                    "ok" to false,
                    "error" to "Bridge returned an incomplete pairing response.",
                )
            }
            val savedName = json.optString("deviceName").ifBlank { deviceName }
            MobileOtpStore.savePairing(
                this,
                serverUrl,
                parsed["relayKey"].orEmpty(),
                resultProfile,
                deviceId,
                deviceToken,
                savedName,
            )
            OtpTrace.clear()
            val heartbeat = MobileApi.heartbeat(MobileOtpStore.config(this))
            mapOf(
                "ok" to true,
                "state" to buildState(),
                "connected" to heartbeat.ok,
                "bridgeError" to heartbeat.error,
            )
        } catch (_: Exception) {
            MobileOtpStore.addLog(this, false, "Pairing failed: invalid bridge response")
            mapOf(
                "ok" to false,
                "error" to "Could not understand the bridge pairing response.",
            )
        }
    }

    private fun postJson(
        url: String,
        token: String?,
        payload: String,
        relayKey: String? = null,
    ): Pair<Int, String> {
        if (!relayKey.isNullOrBlank()) {
            return MobileRelayHttp.postJson(url, token, payload, relayKey)
        }
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                connectTimeout = 4000
                readTimeout = 5000
                useCaches = false
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                setRequestProperty("Accept", "application/json")
                if (!token.isNullOrBlank()) {
                    setRequestProperty("Authorization", "Bearer $token")
                }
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
            code to body
        } catch (error: Exception) {
            0 to (error.message ?: "Could not reach the bridge")
        } finally {
            connection?.disconnect()
        }
    }

    private fun responseError(code: Int, body: String): String {
        val detail = try {
            JSONObject(body).optString("error").takeIf { it.isNotBlank() }
        } catch (_: Exception) {
            null
        }
        if (detail != null) return detail
        return when (code) {
            0 -> {
                val reason = body.trim().replace(Regex("\\s+"), " ").take(180)
                if (reason.isNotEmpty()) {
                    "Could not reach the bridge: $reason"
                } else {
                    "Could not reach the bridge. Check WiFi and the bridge URL."
                }
            }
            401 -> "Pairing code is invalid or expired. Start pairing again in the extension."
            429 -> "Too many attempts. Wait a minute and try again."
            else -> "Pairing failed (HTTP $code)."
        }
    }
}
