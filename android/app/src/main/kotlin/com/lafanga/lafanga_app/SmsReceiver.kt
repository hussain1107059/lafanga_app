package com.lafanga.lafanga_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Manifest-declared receiver so incoming OTP SMS is handled even when the app
 * is in the background or swiped away. Only when the bridge reports a pending
 * OTP request does the phone send the code to the paired local bridge.
 */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (parts.isEmpty()) return

        val appContext = context.applicationContext
        val config = MobileOtpStore.config(appContext)
        if (!config.paired || !config.enabled) return

        val grouped = LinkedHashMap<String, StringBuilder>()
        var timestamp = System.currentTimeMillis()
        for (part in parts) {
            val sender = part.originatingAddress
                ?: part.displayOriginatingAddress
                ?: "Unknown"
            grouped.getOrPut(sender) { StringBuilder() }.append(part.messageBody.orEmpty())
            if (part.timestampMillis > 0) timestamp = part.timestampMillis
        }

        val pendingResult = goAsync()
        val executor = Executors.newSingleThreadExecutor()
        executor.execute {
            try {
                for ((sender, bodyBuilder) in grouped) {
                    handleMessage(appContext, config, sender, bodyBuilder.toString(), timestamp)
                }
            } catch (_: Exception) {
                MobileOtpStore.addLog(appContext, false, "OTP handling error")
            } finally {
                executor.shutdown()
                pendingResult.finish()
            }
        }
    }

    private fun handleMessage(
        context: Context,
        config: MobileConfig,
        sender: String,
        body: String,
        timestamp: Long,
    ) {
        val code = OtpParser.extractBestCode(sender, body) ?: return
        val route = OtpParser.detectRoute(sender, body)
        if (route == null) {
            MobileOtpStore.addLog(
                context,
                false,
                "OTP SMS ignored - not a supported login or payment sender",
            )
            return
        }
        val fingerprint = fingerprint(timestamp, sender, code, body)
        if (MobileOtpStore.isDuplicateSms(context, fingerprint)) return

        val heartbeat = MobileApi.heartbeat(config)
        if (!heartbeat.ok) {
            if (heartbeat.httpCode == 401) {
                MobileOtpStore.addLog(
                    context,
                    false,
                    "Pairing removed - pair again from the extension",
                )
                OtpNotification.show(
                    context,
                    "Lafanga Auto OTP",
                    "Phone pairing was removed. Open the app and pair again from the extension.",
                )
            } else {
                MobileOtpStore.addLog(context, false, "Bridge unreachable - OTP not sent")
                OtpNotification.show(
                    context,
                    "Lafanga Auto OTP",
                    "Could not reach the bridge. Check WiFi and that the PC bridge is running.",
                )
            }
            return
        }

        val pendingPurpose = heartbeat.pendingPurpose
        if (pendingPurpose == null) {
            MobileOtpStore.addLog(context, false, "OTP SMS ignored - no OTP request active")
            return
        }

        if (route.purpose != pendingPurpose) {
            val pendingLabel = if (pendingPurpose == "payment") "Payment" else "Login"
            MobileOtpStore.addLog(
                context,
                false,
                "Different OTP SMS ignored - $pendingLabel OTP is pending",
            )
            return
        }
        val pendingChannel = heartbeat.pendingChannel
        if (!pendingChannel.isNullOrBlank() && route.channel != pendingChannel) {
            val pendingLabel = if (pendingPurpose == "payment") "Payment" else "Login"
            MobileOtpStore.addLog(
                context,
                false,
                "Different wallet OTP ignored - $pendingLabel OTP is pending",
            )
            return
        }

        val result = MobileApi.sendOtp(config, code, route.purpose, route.channel)
        val purposeLabel = if ((result.purpose ?: route.purpose) == "payment") {
            "Payment"
        } else {
            "Login"
        }
        if (result.ok) {
            MobileOtpStore.addLog(context, true, "$purposeLabel OTP delivered to bridge")
            OtpNotification.show(
                context,
                "Lafanga Auto OTP",
                "$purposeLabel OTP sent to the bridge automatically.",
            )
        } else {
            val reason = result.error ?: "OTP delivery failed"
            MobileOtpStore.addLog(context, false, reason)
            if (result.httpCode == 401) {
                OtpNotification.show(
                    context,
                    "Lafanga Auto OTP",
                    "Phone pairing was removed. Pair again from the extension.",
                )
            } else if (result.httpCode != 409) {
                OtpNotification.show(
                    context,
                    "Lafanga Auto OTP",
                    reason,
                )
            }
        }
    }

    private fun fingerprint(
        timestamp: Long,
        sender: String,
        code: String,
        body: String,
    ): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(
            "$timestamp|$sender|$code|${body.length}".toByteArray(Charsets.UTF_8),
        )
        return digest.joinToString("") { "%02x".format(it.toInt() and 0xFF) }
    }
}
