package com.lafanga.lafanga_app

/**
 * Strict OTP extraction for IVAC login SMS and mobile-wallet payment SMS.
 * Mirrors the proven parser used by Lafanga's earlier SMS helper, without
 * storing or logging the message body or the extracted code.
 */
object OtpParser {
    private val underscoreWordRegex = Regex("([a-z]+(?:_[a-z]+)+)", RegexOption.IGNORE_CASE)
    private val digitTokenRegex = Regex("(?<!\\d)(\\d{4,8})(?!\\d)")
    private val dateRegex =
        Regex("\\b\\d{1,2}[/.\\-]\\d{1,2}[/.\\-](?:19|20)\\d{2}\\b")
    private val amountBeforeRegex =
        Regex("(?:tk\\.?|৳|bdt|taka|amount|rs\\.?)\\s*$", RegexOption.IGNORE_CASE)
    private val durationAfterRegex = Regex(
        "^\\s*(?:%|percent|min\\b|mins\\b|minute|minutes|hour|hours|hrs|day|days|second|seconds)",
        RegexOption.IGNORE_CASE,
    )
    private val strongOtpKeywordRegex = Regex(
        "\\b(?:otp|o\\.?t\\.?p|one[\\s_-]?time(?:\\s+(?:password|code|pin))?|" +
            "verification\\s+code|security\\s+code|confirmation\\s+code|" +
            "login\\s+code|authentication\\s+code|passcode|password|pin)\\b",
        RegexOption.IGNORE_CASE,
    )
    private val codeKeywordRegex = Regex("\\bcode\\b", RegexOption.IGNORE_CASE)
    private val numberedCodeRegex = Regex(
        "(?:otp|o\\.?t\\.?p|one[\\s_-]?time(?:\\s+(?:password|code|pin))?|" +
            "verification\\s+code|security\\s+code|confirmation\\s+code|" +
            "login\\s+code|authentication\\s+code|passcode|password|pin|code)" +
            "\\D{0,24}?(?<!\\d)((?:\\d[\\s-]?){4,8})(?!\\d)",
        RegexOption.IGNORE_CASE,
    )
    private val receiptOnlyRegex = Regex(
        "\\b(?:trx\\s*id|transaction\\s*id|txn\\s*id|trxid|txnid|successful|" +
            "succeeded|balance|received|paid|payment of|credited|debited|" +
            "withdraw|withdrawn|deposit|refund)\\b",
        RegexOption.IGNORE_CASE,
    )
    private val promotionRegex = Regex(
        "\\b(?:promo|coupon|discount|offer|voucher|cashback|referral|" +
            "tracking|shipment|order|delivery|delivered|lottery|winner)\\b",
        RegexOption.IGNORE_CASE,
    )
    private val wordDigits = mapOf(
        "zero" to "0",
        "oh" to "0",
        "o" to "0",
        "one" to "1",
        "two" to "2",
        "to" to "2",
        "too" to "2",
        "three" to "3",
        "four" to "4",
        "for" to "4",
        "five" to "5",
        "six" to "6",
        "seven" to "7",
        "eight" to "8",
        "ate" to "8",
        "nine" to "9",
    )
    private val ivacBodyMarkerRegex =
        Regex("\\bivac(?:[-_ ]?bd)?\\b", RegexOption.IGNORE_CASE)

    data class OtpRoute(val purpose: String, val channel: String)

    // Sender rules and channel mapping follow phone_sms_provider's
    // SmsApiClient.routeFor so wallet codes always win over IVAC words in the
    // body and every supported wallet resolves to the same channel name the
    // bridge/payment step uses.
    private val walletSenderRules = listOf(
        "bkash" to "bkash",
        "nagad" to "nagad",
        "rocket" to "rocket",
        "dutchbangla" to "rocket",
        "dbbl" to "rocket",
        "upay" to "upay",
        "surecash" to "surecash",
        "tap" to "tap",
    )
    private val walletShortCodes = mapOf(
        "16247" to "bkash",
        "16167" to "nagad",
        "16216" to "rocket",
        "16268" to "upay",
        "16267" to "surecash",
    )

    // Non-masking gateway senders still carry the wallet name or a shortcode
    // in the SMS body. Same order and Tap verb guard as visa_automation's
    // detectChannel so "tap the link" in a login SMS is not read as Tap wallet.
    private val walletBodyRules = listOf(
        "bkash" to Regex("b[\\s._-]?kash|bkash|(?<!\\d)16247(?!\\d)", RegexOption.IGNORE_CASE),
        "rocket" to Regex(
            "rocket|dbbl|dutch[\\s._-]?bangla|(?<!\\d)16216(?!\\d)",
            RegexOption.IGNORE_CASE,
        ),
        "nagad" to Regex("nagad|(?<!\\d)16167(?!\\d)", RegexOption.IGNORE_CASE),
        "upay" to Regex("upay|(?<!\\d)16268(?!\\d)", RegexOption.IGNORE_CASE),
        "surecash" to Regex("surecash|(?<!\\d)16267(?!\\d)", RegexOption.IGNORE_CASE),
        "tap" to Regex("\\btap\\b|trust\\s*axiata", RegexOption.IGNORE_CASE),
    )
    private val tapVerbHintRegex = Regex(
        "\\btap\\s+(?:the\\s+)?(?:link|here|below|this|these|to|on|for|and)\\b",
        RegexOption.IGNORE_CASE,
    )

    fun isIvacLoginSms(sender: String, body: String): Boolean =
        sender.contains("IVAC", ignoreCase = true) ||
            ivacBodyMarkerRegex.containsMatchIn(normalizeDigits(body))

    private fun walletSenderChannel(compact: String): String? {
        if (compact.isEmpty()) return null
        walletShortCodes[compact]?.let { return it }
        for ((key, channel) in walletSenderRules) {
            val matched = if (key == "tap") {
                compact == "tap" ||
                    compact == "tapbd" ||
                    compact.contains("trustaxiata")
            } else {
                compact.contains(key)
            }
            if (matched) return channel
        }
        return null
    }

    private fun walletBodyChannel(body: String): String? {
        for ((channel, regex) in walletBodyRules) {
            if (!regex.containsMatchIn(body)) continue
            if (channel == "tap" && tapVerbHintRegex.containsMatchIn(body)) continue
            return channel
        }
        return null
    }

    /**
     * Returns the route (purpose + wallet channel) for a supported SMS.
     * Wallet sender wins first, then an IVAC sender, then wallet/IVAC markers
     * in the body. Unknown senders return null and must not be forwarded.
     */
    fun detectRoute(sender: String, body: String): OtpRoute? {
        val normalizedBody = normalizeDigits(body)
        val compact = sender.lowercase().replace(Regex("[^a-z0-9]"), "")

        walletSenderChannel(compact)?.let { return OtpRoute("payment", it) }
        if (sender.contains("IVAC", ignoreCase = true)) {
            return OtpRoute("login", "ivac")
        }
        walletBodyChannel(normalizedBody)?.let { return OtpRoute("payment", it) }
        if (ivacBodyMarkerRegex.containsMatchIn(normalizedBody)) {
            return OtpRoute("login", "ivac")
        }
        return null
    }

    fun detectPurpose(sender: String, body: String): String? =
        detectRoute(sender, body)?.purpose

    fun detectChannel(sender: String, body: String): String? =
        detectRoute(sender, body)?.channel

    fun extractBestCode(sender: String, body: String): String? {
        val normalized = normalizeDigits(body)
        if (isIvacLoginSms(sender, normalized)) {
            extractWordOtp(normalized)?.let { return it }
        }
        return extractOtpCode(normalized)
    }

    fun extractOtpCode(body: String): String? {
        val text = normalizeDigits(body)
        if (text.isBlank()) return null
        val hasStrongKeyword = strongOtpKeywordRegex.containsMatchIn(text)
        val hasCodeKeyword = codeKeywordRegex.containsMatchIn(text)
        if (!hasStrongKeyword && !hasCodeKeyword) return null
        if (!hasStrongKeyword &&
            (receiptOnlyRegex.containsMatchIn(text) || promotionRegex.containsMatchIn(text))
        ) {
            return null
        }
        numberedCode(text)?.let { return it }
        firstPlausibleNumber(text)?.let { return it }
        if (hasStrongKeyword) return extractWordOtp(text)
        return null
    }

    private fun normalizeDigits(body: String): String {
        val out = StringBuilder(body.length)
        for (ch in body) {
            out.append(
                if (ch in '\u09E6'..'\u09EF') ('0' + (ch - '\u09E6')) else ch,
            )
        }
        return out.toString()
    }

    private fun numberedCode(text: String): String? {
        val match = numberedCodeRegex.find(text) ?: return null
        val group = match.groups[1] ?: return null
        val digits = group.value.replace(Regex("\\D"), "")
        return if (isPlausibleOtp(digits, text, group.range.first)) digits else null
    }

    private fun firstPlausibleNumber(text: String): String? {
        for (match in digitTokenRegex.findAll(text)) {
            val digits = match.groupValues[1]
            if (isPlausibleOtp(digits, text, match.range.first)) return digits
        }
        return null
    }

    private fun isPlausibleOtp(digits: String, text: String, index: Int): Boolean {
        if (digits.length !in 4..8) return false
        if (digits.all { it == '0' }) return false
        if (digits.length == 4 &&
            digits.startsWith("20") &&
            dateRegex.containsMatchIn(text)
        ) {
            return false
        }
        val before = text.substring(maxOf(0, index - 12), index)
        if (amountBeforeRegex.containsMatchIn(before)) return false
        val after = text.substring(
            index + digits.length,
            minOf(text.length, index + digits.length + 12),
        )
        if (durationAfterRegex.containsMatchIn(after)) return false
        return true
    }

    fun extractWordOtp(body: String): String? {
        val underscoreMatch = underscoreWordRegex.find(body)
        if (underscoreMatch != null) {
            val result = StringBuilder()
            for (token in underscoreMatch.value.lowercase().split("_", "-")) {
                val digit = wordDigits[token]
                if (digit != null) result.append(digit)
            }
            if (result.length >= 4) return result.toString()
        }
        val runs = ArrayList<String>()
        val current = StringBuilder()
        fun flush() {
            if (current.length >= 4) runs.add(current.toString())
            current.clear()
        }
        val normalized = body.replace("_", " ").replace("-", " ")
        for (token in normalized.lowercase().split(Regex("[^a-z]+"))) {
            val digit = wordDigits[token]
            if (digit != null) current.append(digit) else flush()
        }
        flush()
        return runs.maxByOrNull { it.length }
    }
}
