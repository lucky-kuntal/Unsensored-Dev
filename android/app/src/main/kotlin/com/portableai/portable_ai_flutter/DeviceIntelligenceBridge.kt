package com.portableai.portable_ai_flutter

import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.ComponentCallbacks2
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES20
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.StatFs
import android.provider.MediaStore
import android.system.Os
import android.system.OsConstants
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class DeviceIntelligenceBridge(
    private val context: Context,
) : MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    ComponentCallbacks2 {

    companion object {
        const val METHOD_CHANNEL = "com.portableai.unsensored_dev/device"
        const val EVENT_CHANNEL = "com.portableai.unsensored_dev/device_events"

        @Volatile
        private var nativeLoaded = false

        init {
            nativeLoaded = try {
                System.loadLibrary("undev_probe")
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    private external fun nativeGetPageSize(): Long
    private external fun nativeGetProcSnapshot(): String
    private external fun nativeProbeVulkan(): String

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var eventSink: EventChannel.EventSink? = null
    private var thermalListener: Any? = null
    private var powerSaveReceiver: BroadcastReceiver? = null
    private var callbacksRegistered = false

    @Volatile
    private var cachedGlInfo: Map<String, String>? = null

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    fun detach() {
        unregisterListeners()
        ioExecutor.shutdownNow()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDeviceSnapshot" -> {
                ioExecutor.execute {
                    try {
                        val map = collectDeviceSnapshot(includeGpu = true)
                        mainHandler.post { result.success(map) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("SNAPSHOT_FAILED", e.message, null)
                        }
                    }
                }
            }
            "getLiveTelemetry" -> {
                ioExecutor.execute {
                    try {
                        val map = collectLiveTelemetry()
                        mainHandler.post { result.success(map) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("TELEMETRY_FAILED", e.message, null)
                        }
                    }
                }
            }
            "probeVulkanHardware" -> {
                ioExecutor.execute {
                    try {
                        val vkMap = if (nativeLoaded) {
                            parseKvString(nativeProbeVulkan())
                        } else {
                            mapOf("available" to "0", "error" to "libundev_probe not loaded")
                        }
                        mainHandler.post { result.success(vkMap) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("VULKAN_PROBE_FAILED", e.message, null)
                        }
                    }
                }
            }
            "saveImageToGallery" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val filename = call.argument<String>("filename") ?: "unsensored_dev.png"
                if (bytes == null || bytes.isEmpty()) {
                    result.error("INVALID_ARGS", "bytes missing", null)
                    return
                }
                ioExecutor.execute {
                    try {
                        val savedUri = savePngToGallery(bytes, filename)
                        mainHandler.post { result.success(savedUri) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("SAVE_FAILED", e.message, null)
                        }
                    }
                }
            }
            "shareFile" -> {
                val filePath = call.argument<String>("path")
                val mimeType = call.argument<String>("mimeType") ?: "image/png"
                val title = call.argument<String>("title") ?: "Share"
                if (filePath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "path missing", null)
                    return
                }
                try {
                    val file = File(filePath)
                    if (!file.exists()) {
                        result.error("NOT_FOUND", "File does not exist", null)
                        return
                    }
                    val uri = FileProvider.getUriForFile(
                        context,
                        "${context.packageName}.fileprovider",
                        file
                    )
                    val sendIntent = Intent(Intent.ACTION_SEND).apply {
                        type = mimeType
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    val chooser = Intent.createChooser(sendIntent, title).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(chooser)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SHARE_FAILED", e.message, null)
                }
            }
            "openContentUriFd" -> {
                val uriStr = call.argument<String>("uri")
                if (uriStr.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "uri missing", null)
                    return
                }
                ioExecutor.execute {
                    try {
                        val uri = Uri.parse(uriStr)
                        val pfd = context.contentResolver.openFileDescriptor(uri, "r")
                        if (pfd == null) {
                            mainHandler.post {
                                result.error("OPEN_FD_FAILED", "Null ParcelFileDescriptor", null)
                            }
                            return@execute
                        }
                        val size = pfd.statSize
                        val fd = pfd.detachFd()
                        mainHandler.post {
                            result.success(mapOf("fd" to fd, "sizeBytes" to size))
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("OPEN_FD_FAILED", e.message, null)
                        }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        registerListeners()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        unregisterListeners()
    }

    private fun registerListeners() {
        if (!callbacksRegistered) {
            context.applicationContext.registerComponentCallbacks(this)
            callbacksRegistered = true
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && thermalListener == null) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null) {
                val listener = PowerManager.OnThermalStatusChangedListener { status ->
                    emitEvent(
                        mapOf(
                            "type" to "thermal",
                            "status" to status,
                            "label" to thermalLabel(status)
                        )
                    )
                }
                pm.addThermalStatusListener(listener)
                thermalListener = listener
            }
        }

        if (powerSaveReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context?, intent: Intent?) {
                    val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
                    emitEvent(
                        mapOf(
                            "type" to "powerSave",
                            "enabled" to (pm?.isPowerSaveMode == true)
                        )
                    )
                }
            }
            val filter = IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                context.registerReceiver(receiver, filter)
            }
            powerSaveReceiver = receiver
        }
    }

    private fun unregisterListeners() {
        if (callbacksRegistered) {
            try {
                context.applicationContext.unregisterComponentCallbacks(this)
            } catch (_: Exception) {}
            callbacksRegistered = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && thermalListener != null) {
            try {
                val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
                val listener = thermalListener as? PowerManager.OnThermalStatusChangedListener
                if (pm != null && listener != null) {
                    pm.removeThermalStatusListener(listener)
                }
            } catch (_: Exception) {}
            thermalListener = null
        }
        if (powerSaveReceiver != null) {
            try {
                context.unregisterReceiver(powerSaveReceiver)
            } catch (_: Exception) {}
            powerSaveReceiver = null
        }
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        val sink = eventSink ?: return
        mainHandler.post {
            try {
                sink.success(payload)
            } catch (_: Exception) {}
        }
    }

    @Suppress("DEPRECATION")
    override fun onTrimMemory(level: Int) {
        val severity = when {
            level >= ComponentCallbacks2.TRIM_MEMORY_COMPLETE ||
                level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL -> "critical"
            level >= ComponentCallbacks2.TRIM_MEMORY_MODERATE ||
                level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW -> "low"
            level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN -> "background"
            else -> "moderate"
        }
        emitEvent(
            mapOf(
                "type" to "trimMemory",
                "level" to level,
                "severity" to severity
            )
        )
    }

    override fun onConfigurationChanged(newConfig: Configuration) {}

    @Suppress("OVERRIDE_DEPRECATION", "DEPRECATION")
    override fun onLowMemory() {
        emitEvent(
            mapOf(
                "type" to "trimMemory",
                "level" to ComponentCallbacks2.TRIM_MEMORY_COMPLETE,
                "severity" to "critical"
            )
        )
    }

    private fun collectDeviceSnapshot(includeGpu: Boolean): Map<String, Any?> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am.getMemoryInfo(memInfo)

        val proc = if (nativeLoaded) {
            parseKvString(nativeGetProcSnapshot())
        } else {
            readProcFallback()
        }

        val pageSize = try {
            if (nativeLoaded) nativeGetPageSize() else Os.sysconf(OsConstants._SC_PAGESIZE)
        } catch (_: Throwable) {
            4096L
        }

        val gl = if (includeGpu) queryEglRendererOnce() else (cachedGlInfo ?: emptyMap())
        val vulkan = readVulkanPackageFeatures()
        val thermalBattery = readThermalAndBattery(proc["thermalCelsius"]?.toDoubleOrNull())
        val storage = readInternalStorage()
        val coreFreqs = readCpuMaxFreqKhz()
        val featuresRaw = proc["cpuFeatures"] ?: ""
        val featureList = featuresRaw.split(Regex("\\s+")).filter { it.isNotBlank() }

        return mapOf(
            "nativeBridgeActive" to nativeLoaded,
            "manufacturer" to Build.MANUFACTURER,
            "brand" to Build.BRAND,
            "model" to Build.MODEL,
            "hardware" to Build.HARDWARE,
            "board" to Build.BOARD,
            "socModel" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MODEL else "",
            "socManufacturer" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MANUFACTURER else "",
            "androidRelease" to Build.VERSION.RELEASE,
            "sdkInt" to Build.VERSION.SDK_INT,
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            "pageSizeBytes" to pageSize,
            "totalRamBytes" to memInfo.totalMem,
            "availableRamBytes" to memInfo.availMem,
            "lowMemoryThresholdBytes" to memInfo.threshold,
            "isLowMemory" to memInfo.lowMemory,
            "isLowRamDevice" to am.isLowRamDevice,
            "memoryClassMb" to am.memoryClass,
            "largeMemoryClassMb" to am.largeMemoryClass,
            "procMemTotalBytes" to (proc["memTotal"]?.toLongOrNull() ?: -1L),
            "procMemAvailableBytes" to (proc["memAvailable"]?.toLongOrNull() ?: -1L),
            "procSwapFreeBytes" to (proc["swapFree"]?.toLongOrNull() ?: -1L),
            "processRssBytes" to (proc["vmRss"]?.toLongOrNull() ?: -1L),
            "processSwapBytes" to (proc["vmSwap"]?.toLongOrNull() ?: -1L),
            "cpuCoreCount" to Runtime.getRuntime().availableProcessors(),
            "cpuCoreMaxFreqKhz" to coreFreqs,
            "cpuFeatures" to featureList,
            "gpuVendor" to (gl["vendor"] ?: "Unknown"),
            "gpuRenderer" to (gl["renderer"] ?: "Unknown"),
            "gpuVersion" to (gl["version"] ?: ""),
            "hasVulkan" to vulkan["hasVulkan"],
            "vulkanHardwareVersion" to vulkan["vulkanHardwareVersion"],
            "vulkanHardwareLevel" to vulkan["vulkanHardwareLevel"],
            "vulkanComputeLevel" to vulkan["vulkanComputeLevel"],
            "hasOpenClLibrary" to hasOpenClLibrary(),
            "thermalStatus" to thermalBattery["thermalStatus"],
            "thermalStatusLabel" to thermalBattery["thermalStatusLabel"],
            "thermalCelsius" to thermalBattery["thermalCelsius"],
            "batteryLevel" to thermalBattery["batteryLevel"],
            "isCharging" to thermalBattery["isCharging"],
            "batteryTempCelsius" to thermalBattery["batteryTempCelsius"],
            "isPowerSaveMode" to thermalBattery["isPowerSaveMode"],
            "internalFreeBytes" to storage["freeBytes"],
            "internalTotalBytes" to storage["totalBytes"],
            "appFilesPath" to context.filesDir.absolutePath
        )
    }

    private fun collectLiveTelemetry(): Map<String, Any?> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am.getMemoryInfo(memInfo)

        val proc = if (nativeLoaded) {
            parseKvString(nativeGetProcSnapshot())
        } else {
            readProcFallback()
        }
        val thermalBattery = readThermalAndBattery(proc["thermalCelsius"]?.toDoubleOrNull())
        val storage = readInternalStorage()

        return mapOf(
            "totalRamBytes" to memInfo.totalMem,
            "availableRamBytes" to memInfo.availMem,
            "lowMemoryThresholdBytes" to memInfo.threshold,
            "isLowMemory" to memInfo.lowMemory,
            "procMemAvailableBytes" to (proc["memAvailable"]?.toLongOrNull() ?: -1L),
            "procSwapFreeBytes" to (proc["swapFree"]?.toLongOrNull() ?: -1L),
            "processRssBytes" to (proc["vmRss"]?.toLongOrNull() ?: -1L),
            "processSwapBytes" to (proc["vmSwap"]?.toLongOrNull() ?: -1L),
            "thermalStatus" to thermalBattery["thermalStatus"],
            "thermalStatusLabel" to thermalBattery["thermalStatusLabel"],
            "thermalCelsius" to thermalBattery["thermalCelsius"],
            "batteryLevel" to thermalBattery["batteryLevel"],
            "isCharging" to thermalBattery["isCharging"],
            "batteryTempCelsius" to thermalBattery["batteryTempCelsius"],
            "isPowerSaveMode" to thermalBattery["isPowerSaveMode"],
            "internalFreeBytes" to storage["freeBytes"],
            "internalTotalBytes" to storage["totalBytes"]
        )
    }

    private fun readVulkanPackageFeatures(): Map<String, Any> {
        val pm = context.packageManager
        val hasVk = pm.hasSystemFeature(PackageManager.FEATURE_VULKAN_HARDWARE_VERSION) ||
            pm.hasSystemFeature(PackageManager.FEATURE_VULKAN_HARDWARE_LEVEL)
        var version = 0
        var level = 0
        var compute = 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            for (feature in pm.systemAvailableFeatures) {
                when (feature.name) {
                    PackageManager.FEATURE_VULKAN_HARDWARE_VERSION -> version = feature.version
                    PackageManager.FEATURE_VULKAN_HARDWARE_LEVEL -> level = feature.version
                    PackageManager.FEATURE_VULKAN_HARDWARE_COMPUTE -> compute = feature.version
                }
            }
        }
        return mapOf(
            "hasVulkan" to hasVk,
            "vulkanHardwareVersion" to version,
            "vulkanHardwareLevel" to level,
            "vulkanComputeLevel" to compute
        )
    }

    private fun hasOpenClLibrary(): Boolean {
        val candidates = arrayOf(
            "/vendor/lib64/libOpenCL.so",
            "/system/vendor/lib64/libOpenCL.so",
            "/vendor/lib64/libGLES_mali.so",
            "/system/lib64/libOpenCL.so"
        )
        return candidates.any { path ->
            try {
                File(path).exists()
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun readCpuMaxFreqKhz(): List<Int> {
        val count = Runtime.getRuntime().availableProcessors().coerceAtMost(32)
        val freqs = ArrayList<Int>(count)
        for (i in 0 until count) {
            val file = File("/sys/devices/system/cpu/cpu$i/cpufreq/cpuinfo_max_freq")
            val valKhz = try {
                if (file.exists()) file.readText().trim().toIntOrNull() ?: -1 else -1
            } catch (_: Exception) {
                -1
            }
            freqs.add(valKhz)
        }
        return freqs
    }

    private fun readThermalAndBattery(nativeThermalC: Double?): Map<String, Any?> {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val status = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && pm != null) {
            pm.currentThermalStatus
        } else {
            -1
        }

        val bm = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val cap = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1

        val batteryIntent = try {
            context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        } catch (_: Exception) {
            null
        }
        val chargeStatus = batteryIntent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val isCharging = chargeStatus == BatteryManager.BATTERY_STATUS_CHARGING ||
            chargeStatus == BatteryManager.BATTERY_STATUS_FULL
        val rawBatteryTemp = batteryIntent?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
        val batteryTempC = if (rawBatteryTemp > 0) rawBatteryTemp / 10.0 else null

        val safeThermalC = if (nativeThermalC != null && nativeThermalC > 0) nativeThermalC else null

        return mapOf(
            "thermalStatus" to status,
            "thermalStatusLabel" to thermalLabel(status),
            "thermalCelsius" to safeThermalC,
            "batteryLevel" to cap,
            "isCharging" to isCharging,
            "batteryTempCelsius" to batteryTempC,
            "isPowerSaveMode" to (pm?.isPowerSaveMode == true)
        )
    }

    private fun thermalLabel(status: Int): String = when (status) {
        PowerManager.THERMAL_STATUS_NONE -> "none"
        PowerManager.THERMAL_STATUS_LIGHT -> "light"
        PowerManager.THERMAL_STATUS_MODERATE -> "moderate"
        PowerManager.THERMAL_STATUS_SEVERE -> "severe"
        PowerManager.THERMAL_STATUS_CRITICAL -> "critical"
        PowerManager.THERMAL_STATUS_EMERGENCY -> "emergency"
        PowerManager.THERMAL_STATUS_SHUTDOWN -> "shutdown"
        else -> "unavailable"
    }

    private fun readInternalStorage(): Map<String, Long> {
        return try {
            val stat = StatFs(context.filesDir.absolutePath)
            mapOf(
                "freeBytes" to stat.availableBytes,
                "totalBytes" to stat.totalBytes
            )
        } catch (_: Exception) {
            mapOf("freeBytes" to -1L, "totalBytes" to -1L)
        }
    }

    private fun queryEglRendererOnce(): Map<String, String> {
        cachedGlInfo?.let { return it }
        val info = HashMap<String, String>()
        var dpy = EGL14.EGL_NO_DISPLAY
        var surf = EGL14.EGL_NO_SURFACE
        var ctx = EGL14.EGL_NO_CONTEXT
        val prevDpy = EGL14.eglGetCurrentDisplay()
        val prevDraw = EGL14.eglGetCurrentSurface(EGL14.EGL_DRAW)
        val prevRead = EGL14.eglGetCurrentSurface(EGL14.EGL_READ)
        val prevCtx = EGL14.eglGetCurrentContext()
        try {
            dpy = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (dpy != EGL14.EGL_NO_DISPLAY) {
                val vers = IntArray(2)
                if (EGL14.eglInitialize(dpy, vers, 0, vers, 1)) {
                    val cfgAttr = intArrayOf(
                        EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                        EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                        EGL14.EGL_RED_SIZE, 8,
                        EGL14.EGL_GREEN_SIZE, 8,
                        EGL14.EGL_BLUE_SIZE, 8,
                        EGL14.EGL_NONE
                    )
                    val configs = arrayOfNulls<EGLConfig>(1)
                    val numCfg = IntArray(1)
                    if (EGL14.eglChooseConfig(dpy, cfgAttr, 0, configs, 0, 1, numCfg, 0) && numCfg[0] > 0) {
                        val ctxAttr = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
                        ctx = EGL14.eglCreateContext(dpy, configs[0], EGL14.EGL_NO_CONTEXT, ctxAttr, 0)
                        val surfAttr = intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE)
                        surf = EGL14.eglCreatePbufferSurface(dpy, configs[0], surfAttr, 0)
                        if (ctx != EGL14.EGL_NO_CONTEXT && surf != EGL14.EGL_NO_SURFACE) {
                            if (EGL14.eglMakeCurrent(dpy, surf, surf, ctx)) {
                                info["vendor"] = GLES20.glGetString(GLES20.GL_VENDOR) ?: "Unknown"
                                info["renderer"] = GLES20.glGetString(GLES20.GL_RENDERER) ?: "Unknown"
                                info["version"] = GLES20.glGetString(GLES20.GL_VERSION) ?: ""
                            }
                        }
                    }
                }
            }
        } catch (_: Throwable) {
        } finally {
            try {
                if (prevDpy != EGL14.EGL_NO_DISPLAY && prevCtx != EGL14.EGL_NO_CONTEXT) {
                    EGL14.eglMakeCurrent(prevDpy, prevDraw, prevRead, prevCtx)
                } else if (dpy != EGL14.EGL_NO_DISPLAY) {
                    EGL14.eglMakeCurrent(dpy, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                }
                if (surf != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(dpy, surf)
                if (ctx != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(dpy, ctx)
                if (dpy != EGL14.EGL_NO_DISPLAY && dpy != prevDpy) EGL14.eglTerminate(dpy)
            } catch (_: Throwable) {}
        }
        if (info.isNotEmpty()) cachedGlInfo = info
        return info
    }

    private fun readProcFallback(): Map<String, String> {
        val out = HashMap<String, String>()
        try {
            val memLines = File("/proc/meminfo").readLines()
            for (line in memLines) {
                when {
                    line.startsWith("MemTotal:") -> parseKb(line)?.let { out["memTotal"] = it.toString() }
                    line.startsWith("MemAvailable:") -> parseKb(line)?.let { out["memAvailable"] = it.toString() }
                    line.startsWith("SwapFree:") -> parseKb(line)?.let { out["swapFree"] = it.toString() }
                }
            }
        } catch (_: Exception) {}
        try {
            val statusLines = File("/proc/self/status").readLines()
            for (line in statusLines) {
                when {
                    line.startsWith("VmRSS:") -> parseKb(line)?.let { out["vmRss"] = it.toString() }
                    line.startsWith("VmSwap:") -> parseKb(line)?.let { out["vmSwap"] = it.toString() }
                }
            }
        } catch (_: Exception) {}
        try {
            val featLine = File("/proc/cpuinfo").readLines().firstOrNull { it.startsWith("Features") }
            if (featLine != null) {
                out["cpuFeatures"] = featLine.substringAfter(':').trim()
            }
        } catch (_: Exception) {}
        return out
    }

    private fun parseKb(line: String): Long? {
        val num = Regex("(\\d+)").find(line)?.groupValues?.get(1)?.toLongOrNull() ?: return null
        return num * 1024L
    }

    private fun parseKvString(raw: String): Map<String, String> {
        val out = HashMap<String, String>()
        raw.lineSequence().forEach { line ->
            val idx = line.indexOf('=')
            if (idx > 0) {
                out[line.substring(0, idx)] = line.substring(idx + 1)
            }
        }
        return out
    }

    private fun savePngToGallery(bytes: ByteArray, filename: String): String {
        val safeName = if (filename.lowercase().endsWith(".png")) filename else "$filename.png"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Unsensored Dev")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: throw IllegalStateException("Failed to open output stream")
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return uri.toString()
        } else {
            @Suppress("DEPRECATION")
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                "Unsensored Dev"
            )
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, safeName)
            FileOutputStream(outFile).use { it.write(bytes) }
            return outFile.absolutePath
        }
    }
}
