package __PKG__

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.Locale

/**
 * Watches the Binance app while an order is armed and presses:
 *   1. "Order Verified"  (opens the confirm dialog)
 *   2. "Confirm"         (finishes the maker verification)
 *
 * It does nothing at all unless VerifyState.active() is true, and it only
 * reacts to windows whose package contains "binance".
 */
class VerifyAccessibilityService : AccessibilityService() {

    private val handler = Handler(Looper.getMainLooper())
    private var scheduled = false
    private var lastScanAt = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        VerifyStore.log(this, "accessibility service connected")
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!VerifyState.active()) return
        val pkg = event?.packageName?.toString().orEmpty()
        if (pkg.isNotEmpty() && !pkg.contains("binance", ignoreCase = true)) return
        scheduleScan(350L)
    }

    override fun onInterrupt() = Unit

    private fun scheduleScan(delay: Long) {
        if (scheduled) return
        scheduled = true
        val earliest = lastScanAt + 450L - System.currentTimeMillis()
        handler.postDelayed({
            scheduled = false
            lastScanAt = System.currentTimeMillis()
            scan()
        }, maxOf(delay, earliest, 0L))
    }

    private fun scan() {
        if (!VerifyState.active()) return

        val root = rootInActiveWindow
        if (root == null) {
            scheduleScan(700L)
            return
        }

        val nodes = ArrayList<AccessibilityNodeInfo>()
        collect(root, nodes)
        val labels = nodes.mapNotNull { textOf(it) }.filter { it.isNotBlank() }
        if (labels.isNotEmpty()) VerifyState.lastLabels = labels.take(40)

        when (VerifyState.stage) {
            VerifyState.STAGE_FIND -> {
                val target = findClickable(nodes) { isOrderVerified(it) }
                if (target != null && click(target)) {
                    VerifyStore.log(this, "pressed 'Order Verified' (${VerifyState.order})")
                    VerifyState.stage = VerifyState.STAGE_CONFIRM
                    scheduleScan(1200L)
                    return
                }
                if (looksAlreadyVerified(labels)) {
                    VerifyStore.log(this, "order already past verification (${VerifyState.order})")
                    finish(true, "already-verified")
                    return
                }
            }

            VerifyState.STAGE_CONFIRM -> {
                val target = findClickable(nodes) { isConfirm(it) }
                if (target != null && click(target)) {
                    VerifyStore.log(this, "pressed 'Confirm' (${VerifyState.order})")
                    finish(true, "confirmed")
                    return
                }
            }
        }

        scheduleScan(850L)
    }

    private fun finish(ok: Boolean, note: String) {
        val order = VerifyState.order
        VerifyState.finish(ok, note)
        VerifyStore.log(this, "job ${order ?: "-"} -> ${if (ok) "ok" else "failed"} ($note)")
        try {
            val launch = packageManager.getLaunchIntentForPackage(packageName)
            if (launch != null) {
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_BROUGHT_TO_FRONT)
                startActivity(launch)
            }
        } catch (_: Throwable) {
            // Coming back to the app is a nicety; never fail the job because of it.
        }
    }

    // ---------------------------------------------------------------- nodes

    private fun collect(node: AccessibilityNodeInfo?, out: MutableList<AccessibilityNodeInfo>) {
        if (node == null || out.size > 500) return
        out.add(node)
        for (i in 0 until node.childCount) {
            collect(node.getChild(i), out)
        }
    }

    private fun textOf(node: AccessibilityNodeInfo): String? {
        val text = node.text?.toString()
        val desc = node.contentDescription?.toString()
        return when {
            !text.isNullOrBlank() && !desc.isNullOrBlank() -> "$text $desc"
            !text.isNullOrBlank() -> text
            !desc.isNullOrBlank() -> desc
            else -> null
        }
    }

    private fun findClickable(
        nodes: List<AccessibilityNodeInfo>,
        predicate: (AccessibilityNodeInfo) -> Boolean
    ): AccessibilityNodeInfo? {
        for (node in nodes) {
            if (!predicate(node)) continue
            var current: AccessibilityNodeInfo? = node
            var depth = 0
            while (current != null && depth < 6) {
                if (current.isClickable && current.isEnabled) return current
                current = current.parent
                depth++
            }
        }
        return null
    }

    private fun click(node: AccessibilityNodeInfo): Boolean {
        return try {
            node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        } catch (t: Throwable) {
            false
        }
    }

    private fun norm(value: String?): String =
        (value ?: "").replace(Regex("\\s+"), " ").trim().lowercase(Locale.ROOT)

    private fun isOrderVerified(node: AccessibilityNodeInfo): Boolean {
        val t = norm(textOf(node))
        if (t.isEmpty()) return false
        return t == "order verified" ||
            t.contains("order verified") ||
            t.contains("অর্ডার ভেরিফাইড") ||
            t.contains("অর্ডার ভেরিফাই") ||
            t.contains("ভেরিফাইড করুন")
    }

    private fun isConfirm(node: AccessibilityNodeInfo): Boolean {
        val t = norm(textOf(node))
        if (t.isEmpty()) return false
        return t == "confirm" ||
            t == "ok" ||
            t == "yes" ||
            t == "নিশ্চিত" ||
            t == "নিশ্চিত করুন" ||
            t == "হ্যাঁ" ||
            t == "ঠিক আছে" ||
            t == "সম্মত"
    }

    private fun looksAlreadyVerified(labels: List<String>): Boolean {
        return labels.any { raw ->
            val t = norm(raw)
            t.contains("awaiting buyer") ||
                t.contains("buyer's payment") ||
                t.contains("buyer payment") ||
                t.contains("payment received") ||
                t.contains("ক্রেতার পেমেন্ট") ||
                t.contains("পেমেন্ট পেয়েছি")
        }
    }
}
