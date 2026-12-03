package com.budong.budong_tongxue

import android.graphics.Color
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    private var scan: TeachingDiscovery? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val prefs = getSharedPreferences("teaching_network", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budong/teaching_network")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "discover" -> {
                        scan?.finish()
                        scan = TeachingDiscovery(this, result)
                        scan?.start()
                    }
                    "saved" -> result.success(prefs.getString("endpoint", null))
                    "save" -> {
                        prefs.edit().putString("endpoint", call.arguments as String).apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        scan?.finish()
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 小米 / HyperOS 手势导航在透明导航条下会画成黑色，这里显式给白色，
        // 与界面白色底栏一致，底部就不会出现黑条。
        window.navigationBarColor = Color.WHITE
        window.statusBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
            window.isStatusBarContrastEnforced = false
        }
    }
}
