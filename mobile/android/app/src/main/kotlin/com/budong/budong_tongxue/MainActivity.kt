package com.budong.budong_tongxue

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.speech.RecognitionService
import android.speech.SpeechRecognizer
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    private var scan: TeachingDiscovery? = null
    private val recorder by lazy { TeachingRecorder(this) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budong/speech_diagnostics")
            .setMethodCallHandler { call, result ->
                if (call.method != "recognizer") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val permission = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                    PackageManager.PERMISSION_GRANTED
                val providers = packageManager.queryIntentServices(
                    Intent(RecognitionService.SERVICE_INTERFACE), 0
                ).size
                result.success(mapOf(
                    "sdk" to Build.VERSION.SDK_INT,
                    "permission" to permission,
                    "available" to SpeechRecognizer.isRecognitionAvailable(this),
                    "providers" to providers,
                ))
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budong/teaching_recording")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> recorder.start(result)
                    "status" -> result.success(recorder.status())
                    "finish" -> recorder.finish(result)
                    "cancel" -> {
                        recorder.cancel()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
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

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == TeachingRecorder.PERMISSION_REQUEST) {
            recorder.permissionResult(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        }
    }

    override fun onDestroy() {
        recorder.cancel()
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
