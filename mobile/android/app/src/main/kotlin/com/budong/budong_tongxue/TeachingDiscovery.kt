package com.budong.budong_tongxue

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.util.ArrayDeque

/** Serial resolution also works on Android versions that allow only one outstanding resolve. */
@Suppress("DEPRECATION")
internal class TeachingDiscovery(context: Context, private val result: MethodChannel.Result) :
    NsdManager.DiscoveryListener {
    private val manager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val ui = Handler(Looper.getMainLooper())
    private val queue = ArrayDeque<NsdServiceInfo>()
    private val endpoints = linkedMapOf<String, String>()
    private val deadline = Runnable { finish() }
    private var resolving = false
    private var done = false

    fun start() {
        ui.postDelayed(deadline, 4000)
        try {
            manager.discoverServices("_budong-teach._tcp", NsdManager.PROTOCOL_DNS_SD, this)
        } catch (_: RuntimeException) {
            finish()
        }
    }

    fun finish() {
        if (done) return
        done = true
        ui.removeCallbacks(deadline)
        runCatching { manager.stopServiceDiscovery(this) }
        result.success(endpoints.values.distinct())
    }

    override fun onServiceFound(info: NsdServiceInfo) {
        ui.post {
            if (!done) {
                queue.addLast(info)
                resolveNext()
            }
        }
    }

    private fun resolveNext() {
        if (done || resolving || queue.isEmpty()) return
        val info = queue.removeFirst()
        resolving = true
        val listener = object : NsdManager.ResolveListener {
            override fun onResolveFailed(service: NsdServiceInfo, code: Int) = resolved(null)
            override fun onServiceResolved(service: NsdServiceInfo) = resolved(service)
            private fun resolved(service: NsdServiceInfo?) {
                ui.post {
                    val host = service?.host as? Inet4Address
                    if (!done && host != null && service.port in 1..65535) {
                        endpoints[info.serviceName] = "${host.hostAddress}:${service.port}"
                    }
                    resolving = false
                    resolveNext()
                }
            }
        }
        try {
            manager.resolveService(info, listener)
        } catch (_: RuntimeException) {
            resolving = false
            ui.post { resolveNext() }
        }
    }

    override fun onServiceLost(service: NsdServiceInfo) {
        ui.post { endpoints.remove(service.serviceName) }
    }

    override fun onDiscoveryStarted(type: String) {}
    override fun onDiscoveryStopped(type: String) {}
    override fun onStartDiscoveryFailed(type: String, code: Int) { ui.post { finish() } }
    override fun onStopDiscoveryFailed(type: String, code: Int) { ui.post { finish() } }
}
