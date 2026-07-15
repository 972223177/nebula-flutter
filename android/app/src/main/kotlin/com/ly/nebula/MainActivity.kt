package com.ly.nebula

import android.os.Bundle
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.nebula.flutter/platform_capability"
        private const val LIFECYCLE_CHANNEL = "nebula/lifecycle"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // 必须在 super.onCreate 之前调用，让 androidx.core.splashscreen 在
        // FlutterActivity 初始化前接管 window，将 brand 极光深紫 splash 渲染上屏。
        // splash 在 Flutter 绘制首帧后自动消失。
        installSplashScreen()
        super.onCreate(savedInstanceState)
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

    override fun onDestroy() {
        // 防御性补齐：Android 使用 Vulkan 后端，graceful 退出时同样应释放 GPU 资源
        // （表现为资源泄漏，非必崩）。在 super.onDestroy()（可能销毁引擎）之前尽力
        // 通知 Dart 释放；无法保证 Dart dispose 在进程 terminate 前完成，且用户杀进程
        // 多为系统 SIGKILL 不触发本回调。与 iOS 同为 best-effort。
        flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
            MethodChannel(messenger, LIFECYCLE_CHANNEL)
                .invokeMethod("requestTerminateCleanup", null)
        }
        super.onDestroy()
    }
}
