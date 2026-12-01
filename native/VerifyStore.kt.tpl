package __PKG__

import android.content.Context
import android.webkit.CookieManager
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Small shared-preferences store for the auto-verify service: the on/off flag,
 * the shop base URL, the web session cookie and a rolling log the app shows.
 */
object VerifyStore {
    private const val PREFS = "auto_verify"
    private const val WEB_PREFS = "webview_session"
    private const val WEB_COOKIE_KEY = "cookies"
    private const val LOG_KEY = "log"
    private const val LOG_LIMIT = 40
    private const val BASE_DEFAULT = "https://exchenge.narailexpress.net"

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun isEnabled(ctx: Context): Boolean = prefs(ctx).getBoolean("enabled", false)

    fun setEnabled(ctx: Context, value: Boolean) {
        prefs(ctx).edit().putBoolean("enabled", value).apply()
    }

    fun baseUrl(ctx: Context): String {
        val saved = prefs(ctx).getString("base_url", null)
        return if (saved.isNullOrBlank()) BASE_DEFAULT else saved.trimEnd('/')
    }

    fun setBaseUrl(ctx: Context, url: String) {
        if (url.isBlank()) return
        prefs(ctx).edit().putString("base_url", url.trimEnd('/')).apply()
    }

    /**
     * The Laravel session cookie. Prefer the live WebView cookie store, fall
     * back to the copy MainActivity keeps on disk (survives a process kill).
     */
    fun cookie(ctx: Context): String {
        val live = try {
            CookieManager.getInstance().getCookie(baseUrl(ctx)) ?: ""
        } catch (t: Throwable) {
            ""
        }
        val saved = ctx.getSharedPreferences(WEB_PREFS, Context.MODE_PRIVATE)
            .getString(WEB_COOKIE_KEY, "") ?: ""

        return when {
            live.contains("_session=") -> live
            saved.contains("_session=") -> saved
            live.isNotBlank() -> live
            else -> saved
        }
    }

    fun log(ctx: Context, line: String) {
        val stamp = SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(Date())
        val trimmed = line.replace("\n", " ").take(220)
        val previous = prefs(ctx).getString(LOG_KEY, "") ?: ""
        val lines = (listOf("$stamp $trimmed") + previous.split("\n"))
            .filter { it.isNotBlank() }
            .take(LOG_LIMIT)
        prefs(ctx).edit().putString(LOG_KEY, lines.joinToString("\n")).apply()
    }

    fun logs(ctx: Context): List<String> =
        (prefs(ctx).getString(LOG_KEY, "") ?: "").split("\n").filter { it.isNotBlank() }

    fun clearLogs(ctx: Context) {
        prefs(ctx).edit().remove(LOG_KEY).apply()
    }

    fun setLast(ctx: Context, key: String, value: String) {
        prefs(ctx).edit().putString("last_$key", value.take(400)).apply()
    }

    fun last(ctx: Context, key: String): String = prefs(ctx).getString("last_$key", "") ?: ""
}
