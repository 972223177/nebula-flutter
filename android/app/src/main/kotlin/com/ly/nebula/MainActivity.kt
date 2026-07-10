package com.ly.nebula

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.nebula.flutter/platform_capability"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 注册 PlatformCapabilityDetector 的 MethodChannel；具体能力采集逻辑收敛在
        // PlatformCapabilityHandler，本类仅负责注册插件。
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler(PlatformCapabilityHandler(this))
    }
}
