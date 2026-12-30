package com.lafanga.lafanga_app

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.net.Inet4Address
import java.net.NetworkInterface
import java.util.Collections

/**
 * Reports the phone's current LAN address and active transport type so the app
 * can show when its network (and therefore IP) changes.
 */
object NetworkHelper {
    data class Snapshot(val ip: String?, val networkType: String)

    private fun isUsableIpv4(address: java.net.InetAddress?): Boolean {
        val ipv4 = address as? Inet4Address ?: return false
        return !ipv4.isLoopbackAddress && !ipv4.isLinkLocalAddress
    }

    fun snapshot(context: Context): Snapshot {
        val cm = context.applicationContext
            .getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val network = cm?.activeNetwork ?: return Snapshot(null, "offline")
        val caps = cm.getNetworkCapabilities(network) ?: return Snapshot(null, "offline")
        val type = when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
            else -> "other"
        }
        if (type == "mobile") return Snapshot(null, "mobile")
        val linkIp = try {
            cm.getLinkProperties(network)
                ?.linkAddresses
                ?.asSequence()
                ?.map { it.address }
                ?.firstOrNull { isUsableIpv4(it) }
                ?.hostAddress
        } catch (_: Exception) {
            null
        }
        if (linkIp != null) return Snapshot(linkIp, type)
        // Fallback for devices where LinkProperties redacts addresses: read
        // the WiFi/Ethernet interface directly.
        val fallback = try {
            Collections.list(NetworkInterface.getNetworkInterfaces())
                .asSequence()
                .filter { iface ->
                    iface.isUp && !iface.isLoopback &&
                        (iface.name.startsWith("wlan") ||
                            iface.name.startsWith("wifi") ||
                            iface.name.startsWith("eth"))
                }
                .flatMap { iface -> Collections.list(iface.inetAddresses).asSequence() }
                .firstOrNull { isUsableIpv4(it) }
                ?.hostAddress
        } catch (_: Exception) {
            null
        }
        return Snapshot(fallback, type)
    }
}
