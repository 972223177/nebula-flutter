package com.ly.nebula

import android.app.ActivityManager
import android.content.Context
import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// 平台能力 MethodChannel 处理器：实现 GPU 探测、内存采集与磁盘空间查询，
/// 与 Dart 侧 [PlatformCapabilityDetector] 对应。MainActivity 仅负责注册，
/// 具体实现收敛于此，避免 Activity 膨胀。
class PlatformCapabilityHandler(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilityFacts" -> handleGetCapabilityFacts(result)
            "getFreeDiskBytes" -> handleGetFreeDiskBytes(call, result)
            else -> result.notImplemented()
        }
    }

    /// 采集 GPU 后端（Vulkan）与内存事实，返回字典给 Dart 侧。
    private fun handleGetCapabilityFacts(result: MethodChannel.Result) {
        // packageManager 在 Android 框架中为可空属性，运行中极少为空。
        // 防御性保护：为空时降级为「无 GPU 后端」，避免空指针导致整个探测失败。
        val packageManager = context.packageManager
        val (gpuBackend, isGpuAvailable) = if (packageManager != null) {
            // GPU：Vulkan 1.1+ 才认为有可用 GPU 后端。
            // 正确的功能名是 PackageManager.FEATURE_VULKAN = "android.hardware.vulkan"
            // （"android.hardware.vulkan.version" 并非合法 feature，会导致 hasSystemFeature 恒为 false）。
            // 版本通过 getSystemAvailableFeatures() 遍历 FeatureInfo.version 取得（编码 major*1000+minor，
            // Vulkan 1.0 -> 1000, 1.1 -> 1100）。不依赖 getSystemFeatureLevel，避免低 compileSdk 解析失败。
            val vulkanFeature = "android.hardware.vulkan"
            val hasVulkan = packageManager.hasSystemFeature(vulkanFeature)
            val vulkanLevel = if (hasVulkan) {
                packageManager.systemAvailableFeatures
                    .firstOrNull { it.name == vulkanFeature }?.version ?: 0
            } else {
                0
            }
            // 要求 Vulkan 1.1+（M4 修正：避免 >=1 恒真误判）。
            val gpuAvailable = vulkanLevel >= 1100
            Pair(if (gpuAvailable) "vulkan" else "cpu", gpuAvailable)
        } else {
            Pair("cpu", false)
        }

        // 内存：ActivityManager.MemoryInfo 取总内存与可用内存。
        val activityManager =
            context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        activityManager.getMemoryInfo(memInfo)

        result.success(
            mapOf(
                "gpuBackend" to gpuBackend,
                "isGpuAvailable" to isGpuAvailable,
                "totalMemoryBytes" to memInfo.totalMem,
                "availableMemoryBytes" to memInfo.availMem,
                "platform" to "android"
            )
        )
    }

    /// 查询 [path] 所在卷的可用磁盘字节数（下载前空间预检）。
    private fun handleGetFreeDiskBytes(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        if (path == null) {
            result.error("bad_args", "path required", null)
            return
        }

        try {
            // 使用路径本身或父目录查询磁盘空间（当路径不存在时）
            val file = File(path)
            var targetPath = path

            // 如果路径不存在，尝试使用其父目录
            if (!file.exists()) {
                val parent = file.parentFile
                if (parent != null && parent.exists()) {
                    targetPath = parent.absolutePath
                } else {
                    // 如果父目录也不存在，使用应用私有目录作为兜底
                    targetPath = context.applicationContext.getExternalFilesDir(null)?.absolutePath
                        ?: context.applicationContext.filesDir.absolutePath
                }
            }

            val stat = StatFs(targetPath)
            val available =
                stat.availableBlocksLong * stat.blockSizeLong
            result.success(available)
        } catch (e: Exception) {
            result.error("io_error", e.message, null)
        }
    }
}
