package __PKG__

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val cookieChannelName = "app/cookies"
    private val verifyChannelName = "app/verify"
    private val prefsName = "webview_session"
    private val cookieKey = "cookies"
    private val cookieUrl = "https://exchenge.narailexpress.net"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        restoreCookies()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        restoreCookies()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, cookieChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "flush" -> {
                        try {
                            saveCookies()
                            CookieManager.getInstance().flush()
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("flush_failed", e.message, null)
                        }
                    }
                    "sessionStatus" -> {
                        val cookie = try {
                            CookieManager.getInstance().getCookie(cookieUrl) ?: ""
                        } catch (e: Exception) { "" }
                        val backup = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                            .getString(cookieKey, null) ?: ""
                        val names = cookie.split(";").map { it.trim().substringBefore("=") }.filter { it.isNotEmpty() }
                        val backupNames = backup.split(";").map { it.trim().substringBefore("=") }.filter { it.isNotEmpty() }
                        result.success(mapOf(
                            "names" to names,
                            "backupNames" to backupNames,
                            "hasSession" to names.any { it.endsWith("_session") },
                            "hasBackup" to backupNames.any { it.endsWith("_session") },
                            "cookieLength" to cookie.length
                        ))
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, verifyChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(verifyStatus())

                    "start" -> {
                        val base = call.argument<String>("baseUrl")
                        if (!base.isNullOrBlank()) VerifyStore.setBaseUrl(this, base)
                        saveCookies()
                        try { CookieManager.getInstance().flush() } catch (_: Throwable) {}
                        ensureNotificationPermission()
                        try {
                            startVerifyService(Intent(this, VerifyPollService::class.java))
                            result.success(verifyStatus())
                        } catch (t: Throwable) {
                            result.error("start_failed", t.message, null)
                        }
                    }

                    "stop" -> {
                        VerifyStore.setEnabled(this, false)
                        stopService(Intent(this, VerifyPollService::class.java))
                        VerifyStore.log(this, "stop requested")
                        result.success(verifyStatus())
                    }

                    "test" -> {
                        val order = call.argument<String>("order")?.trim().orEmpty()
                        if (order.isEmpty()) {
                            result.error("bad_order", "Order number is required", null)
                        } else {
                            saveCookies()
                            try { CookieManager.getInstance().flush() } catch (_: Throwable) {}
                            ensureNotificationPermission()
                            val intent = Intent(this, VerifyPollService::class.java)
                                .putExtra(VerifyPollService.EXTRA_TEST_ORDER, order)
                            try {
                                startVerifyService(intent)
                                result.success(true)
                            } catch (t: Throwable) {
                                result.error("start_failed", t.message, null)
                            }
                        }
                    }

                    "accessibilitySettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                            result.success(true)
                        } catch (t: Throwable) {
                            result.error("settings_failed", t.message, null)
                        }
                    }

                    "batterySettings" -> {
                        try {
                            val power = getSystemService(PowerManager::class.java)
                            if (power != null && !power.isIgnoringBatteryOptimizations(packageName)) {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                        Uri.parse("package:$packageName")
                                    )
                                )
                            } else {
                                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            }
                        } catch (t: Throwable) {
                            try {
                                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            } catch (_: Throwable) {}
                        }
                        result.success(true)
                    }

                    "clearLogs" -> {
                        VerifyStore.clearLogs(this)
                        result.success(verifyStatus())
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun startVerifyService(intent: Intent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun ensureNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7301)
        }
    }

    private fun verifyStatus(): Map<String, Any?> {
        val enabledServices = try {
            Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
        } catch (t: Throwable) {
            ""
        }
        val short = "$packageName/.VerifyAccessibilityService"
        val full = "$packageName/${VerifyAccessibilityService::class.java.name}"
        val accessibility = enabledServices.split(':').any { part ->
            part.equals(short, true) ||
                part.equals(full, true) ||
                (part.contains(packageName) && part.contains("VerifyAccessibilityService"))
        }

        val power = getSystemService(PowerManager::class.java)
        val ignoringBattery = try {
            power?.isIgnoringBatteryOptimizations(packageName) ?: false
        } catch (t: Throwable) {
            false
        }

        return mapOf(
            "accessibility" to accessibility,
            "enabled" to VerifyStore.isEnabled(this),
            "cookie" to VerifyStore.cookie(this).contains("_session="),
            "binance" to isInstalled("com.binance.dev"),
            "battery" to ignoringBattery,
            "logs" to VerifyStore.logs(this),
            "lastResult" to VerifyStore.last(this, "result"),
            "current" to VerifyStore.last(this, "current"),
            "baseUrl" to VerifyStore.baseUrl(this)
        )
    }

    private fun isInstalled(pkg: String): Boolean {
        return try {
            packageManager.getPackageInfo(pkg, 0)
            true
        } catch (t: Throwable) {
            false
        }
    }

    override fun onResume() {
        super.onResume()
        restoreCookies()
    }

    override fun onPause() {
        saveCookies()
        CookieManager.getInstance().flush()
        super.onPause()
    }

    override fun onStop() {
        saveCookies()
        CookieManager.getInstance().flush()
        super.onStop()
    }

    /** Keep a copy of the WebView cookies outside the WebView store. */
    private fun saveCookies() {
        try {
            val cookie = CookieManager.getInstance().getCookie(cookieUrl) ?: return
            if (cookie.isBlank()) return
            getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                .edit().putString(cookieKey, cookie).apply()
        } catch (_: Exception) {}
    }

    /** Put the saved cookies back before the first page load. */
    private fun restoreCookies() {
        try {
            val cm = CookieManager.getInstance()
            cm.setAcceptCookie(true)

            val existing = cm.getCookie(cookieUrl) ?: ""
            val saved = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                .getString(cookieKey, null) ?: return
            if (saved.isBlank()) return

            var restored = 0
            for (part in saved.split(";")) {
                val kv = part.trim()
                if (kv.isEmpty() || !kv.contains("=")) continue
                val name = kv.substringBefore("=").trim()
                if (name.isEmpty()) continue
                // Only fill in cookies the WebView cookie store has lost.
                if (existing.contains("$name=")) continue
                cm.setCookie(cookieUrl, "$kv; path=/; domain=exchenge.narailexpress.net; Secure")
                restored++
            }
            if (restored > 0) cm.flush()
        } catch (_: Exception) {}
    }
}
