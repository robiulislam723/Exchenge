package __PKG__

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Foreground service that polls the shop for queued "Order Verified" jobs and
 * hands each one to the accessibility clicker through the Binance app.
 *
 * Runs only while the user has switched auto-verify on (and again after a
 * reboot if it was on), so the phone can be left alone while orders come in.
 */
class VerifyPollService : Service() {

    private val handler = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private var stopping = false

    private val pollRunnable = Runnable { tick() }

    companion object {
        const val ACTION_STOP = "__PKG__.verify.STOP"
        const val EXTRA_TEST_ORDER = "test_order"

        private const val CHANNEL = "auto_verify"
        private const val NOTIF_ID = 7311
        private const val BINANCE_PACKAGE = "com.binance.dev"
        private const val POLL_IDLE_MS = 20_000L
        private const val POLL_AFTER_JOB_MS = 3_000L
        private const val POLL_AFTER_FAIL_MS = 20_000L
        private const val JOB_TIMEOUT_SECONDS = 150L
    }

    override fun onCreate() {
        super.onCreate()
        createChannel()
        startForeground(NOTIF_ID, buildNotification("Starting..."))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopping = true
            VerifyStore.setEnabled(this, false)
            VerifyStore.log(this, "service stopped by user")
            stopSelf()
            return START_NOT_STICKY
        }

        stopping = false
        val testOrder = intent?.getStringExtra(EXTRA_TEST_ORDER)
        if (testOrder.isNullOrBlank()) {
            VerifyStore.setEnabled(this, true)
            VerifyStore.log(this, "service started")
            startForeground(NOTIF_ID, buildNotification("Watching for orders"))
            handler.postDelayed(pollRunnable, 1200L)
        } else {
            startForeground(NOTIF_ID, buildNotification("Test: $testOrder"))
            handler.postDelayed({ runJob(testOrder, 0L, test = true) }, 900L)
        }

        return START_STICKY
    }

    override fun onDestroy() {
        stopping = true
        handler.removeCallbacksAndMessages(null)
        io.shutdownNow()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    // -------------------------------------------------------------- polling

    private fun tick() {
        if (stopping) return
        // CookieManager must be read on the main thread, so grab it here.
        val cookie = VerifyStore.cookie(this)
        io.execute {
            val fetched = try {
                fetchQueue(cookie)
            } catch (t: Throwable) {
                null to (t.message ?: t.javaClass.simpleName)
            }
            handler.post {
                if (stopping) return@post
                val rows = fetched.first
                if (rows == null) {
                    updateNotification("Offline: ${fetched.second.take(60)}")
                    scheduleNext(POLL_IDLE_MS)
                    return@post
                }
                if (rows.isEmpty()) {
                    updateNotification("Watching for orders")
                    scheduleNext(POLL_IDLE_MS)
                    return@post
                }
                if (VerifyState.active()) {
                    scheduleNext(POLL_AFTER_JOB_MS)
                    return@post
                }
                val row = rows.first()
                val order = row.optString("order")
                if (order.isBlank()) {
                    scheduleNext(POLL_IDLE_MS)
                    return@post
                }
                runJob(order, row.optLong("created_ms", 0L), test = false)
            }
        }
    }

    private fun scheduleNext(delayMs: Long) {
        if (stopping) return
        handler.removeCallbacks(pollRunnable)
        handler.postDelayed(pollRunnable, delayMs)
    }

    private fun runJob(order: String, createdMs: Long, test: Boolean) {
        updateNotification("Verifying ${order.takeLast(6)}")
        VerifyStore.setLast(this, "current", order)
        VerifyState.arm(order, JOB_TIMEOUT_SECONDS) { ok, note ->
            onJobFinished(order, ok, note, test)
        }

        openOrder(order, createdMs)

        handler.postDelayed({
            if (VerifyState.order == order) {
                VerifyState.finish(false, "timeout-no-screen")
            }
        }, JOB_TIMEOUT_SECONDS * 1000 + 500)
    }

    private fun onJobFinished(order: String, ok: Boolean, note: String, test: Boolean) {
        if (test) {
            VerifyStore.log(this, "test $order -> ${if (ok) "ok" else "failed"} ($note)")
            VerifyStore.setLast(this, "result", "test $order: ${if (ok) "ok" else "failed"} ($note)")
            updateNotification("Test finished: ${if (ok) "ok" else "failed"}")
            handler.postDelayed({ stopSelf() }, 2500L)
            return
        }

        updateNotification(if (ok) "Verified ${order.takeLast(6)}" else "Failed ${order.takeLast(6)}")
        val labels = VerifyState.lastLabels
        val cookie = VerifyStore.cookie(this)

        io.execute {
            val payload = JSONObject().apply {
                put("order", order)
                put("stage", note)
            }
            val endpoint: String
            if (ok) {
                endpoint = "done"
            } else {
                endpoint = "fail"
                payload.put("reason", note)
                payload.put("labels", JSONArray(labels))
            }
            val result = try {
                val res = request("POST", endpoint, payload.toString(), cookie)
                "${res.first}"
            } catch (t: Throwable) {
                "error:${t.message}"
            }
            VerifyStore.log(this, "report $endpoint $order -> $result")
            VerifyStore.setLast(this, "result", "$order: ${if (ok) "ok" else "failed"} ($note) [$result]")
            handler.post {
                scheduleNext(if (ok) POLL_AFTER_JOB_MS else POLL_AFTER_FAIL_MS)
            }
        }
    }

    // ---------------------------------------------------------------- order

    private fun openOrder(order: String, createdMs: Long) {
        val url = "https://c2c.binance.com/en/fiatOrderDetail?orderNo=$order" +
            if (createdMs > 0L) "&createdAt=$createdMs" else ""

        val view = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
            addCategory(Intent.CATEGORY_BROWSABLE)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

        // Prefer the Binance app. If it does not claim the link, Android falls
        // back to a browser, which cannot see the logged-in Binance session, so
        // we report the failure instead of pretending the job ran.
        try {
            startActivity(Intent(view).setPackage(BINANCE_PACKAGE))
            VerifyStore.log(this, "opened Binance order $order")
            return
        } catch (_: Throwable) {
            VerifyStore.log(this, "Binance did not claim the order link")
        }

        try {
            startActivity(view)
            VerifyStore.log(this, "opened order $order without package pin")
        } catch (t: Throwable) {
            VerifyStore.log(this, "cannot open order $order: ${t.message}")
            VerifyState.finish(false, "cannot-open-order")
        }
    }

    // ------------------------------------------------------------------ api

    private fun fetchQueue(cookie: String): Pair<List<JSONObject>?, String> {
        val res = request("GET", "queue", null, cookie)
        val code = res.first
        if (code == 401 || code == 302 || code == 419 || code == 403) {
            return null to "session expired ($code)"
        }
        if (code !in 200..299) return null to "HTTP $code"

        val json = JSONObject(res.second)
        val arr = json.optJSONArray("orders") ?: JSONArray()
        val rows = ArrayList<JSONObject>()
        for (i in 0 until arr.length()) {
            arr.optJSONObject(i)?.let { rows.add(it) }
        }
        return rows to "ok"
    }

    private fun request(method: String, path: String, body: String?, cookie: String): Pair<Int, String> {
        val base = VerifyStore.baseUrl(this)
        val conn = (URL("$base/internal/app/verify/$path").openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 15_000
            readTimeout = 25_000
            instanceFollowRedirects = false
        }

        if (cookie.isNotBlank()) conn.setRequestProperty("Cookie", cookie)
        conn.setRequestProperty("Accept", "application/json")
        conn.setRequestProperty("User-Agent", "ExchengeApp-AutoVerify/1.2")

        if (body != null) {
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
        }

        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
        conn.disconnect()
        return code to text
    }

    // --------------------------------------------------------- notification

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL,
                "Auto verify",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps Binance order verification running in the background"
                setShowBadge(false)
            }
            getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(text: String): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val launch = packageManager.getLaunchIntentForPackage(packageName)
        val openIntent = if (launch != null) {
            PendingIntent.getActivity(
                this, 10, launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else null

        val stopIntent = PendingIntent.getService(
            this, 11,
            Intent(this, VerifyPollService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIcon = Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel)

        builder
            .setContentTitle("Exchange auto verify")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(Notification.Action.Builder(stopIcon, "Stop", stopIntent).build())

        if (openIntent != null) builder.setContentIntent(openIntent)
        return builder.build()
    }

    private fun updateNotification(text: String) {
        try {
            getSystemService(NotificationManager::class.java)?.notify(NOTIF_ID, buildNotification(text))
        } catch (_: Throwable) {
        }
    }
}
